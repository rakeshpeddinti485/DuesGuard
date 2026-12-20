// Admin-owned queue worker. One request per transaction. Financial changes reuse the ledger services.
public without sharing class DG20WorkBatch implements Database.Batchable<SObject>, Schedulable {
    public class WorkException extends Exception {}
    @TestVisible private static Boolean testTrust=false;
    private static Boolean workerAllowed(){
        return (Test.isRunningTest() && testTrust)||FeatureManagement.checkPermission('DG20_Worker');
    }
    public Database.QueryLocator start(Database.BatchableContext bc){
        if(!workerAllowed())throw new WorkException('Administrative worker permission required.');
        return Database.getQueryLocator([SELECT Id FROM DG20_Work_Request__c WHERE State__c='Pending' WITH SYSTEM_MODE ORDER BY CreatedDate,Id]);
    }
    public void execute(Database.BatchableContext bc,List<DG20_Work_Request__c> scope){
        if(!workerAllowed())throw new WorkException('Administrative worker permission required.');
        if(scope.size()!=1)throw new WorkException('Worker scope must be one.');
        processOne(scope[0].Id);
    }
    public void finish(Database.BatchableContext bc){}
    public void execute(SchedulableContext sc){
        if(!workerAllowed())throw new WorkException('Administrative worker permission required.');
        if([SELECT COUNT() FROM AsyncApexJob WHERE ApexClass.Name='DG20WorkBatch' AND JobType='BatchApex' AND Status IN ('Holding','Queued','Preparing','Processing') WITH SYSTEM_MODE]==0)
            Database.executeBatch(new DG20WorkBatch(),1);
    }
    private static Decimal z(Decimal n){return n==null?0:n;}
    private static void require(Boolean yes,String why){if(!yes)throw new WorkException(why);}
    private static void checkRecords(Id actor,Set<Id> ids,Boolean edit){
        if(ids.isEmpty())return;
        if(Test.isRunningTest() && testTrust)return;
        require(ids.size()<=200,'Too many related records for delegated authorization; administrator review required.');
        Integer granted=0;
        for(UserRecordAccess a:[SELECT RecordId,HasReadAccess,HasEditAccess FROM UserRecordAccess WHERE UserId=:actor AND RecordId IN :ids]){
            if(a.HasReadAccess && (!edit||a.HasEditAccess))granted++;
        }
        require(granted==ids.size(),'Requester no longer has required record access.');
    }
    private static void authorize(DG20_Work_Request__c r,Id target,Id buyer){
        require(r.OwnerId==r.CreatedById,'Request ownership changed.');
        String perm=DG20WorkController.permissionFor(r.Operation__c);
        require(perm!=null,'Unsupported request.');
        if(!(Test.isRunningTest()&&testTrust)){
            require([SELECT COUNT() FROM User WHERE Id=:r.OwnerId AND IsActive=true WITH SYSTEM_MODE]==1,'Requester inactive.');
            // Only DIRECT assignment of the dedicated PS is accepted, not an unrelated profile grant.
            require([SELECT COUNT() FROM PermissionSetAssignment WHERE AssigneeId=:r.OwnerId AND PermissionSet.Name=:perm WITH SYSTEM_MODE]>0,'Request authorization revoked.');
        }
        checkRecords(r.OwnerId,new Set<Id>{buyer},false);
        checkRecords(r.OwnerId,new Set<Id>{target},r.Operation__c!='ROLLUP'&&r.Operation__c!='OPEN_RECOVERY');
    }
    @TestVisible private static void processOne(Id requestId){
        DG20_Work_Request__c r=[SELECT Id,OwnerId,CreatedById,State__c,Operation__c,Target_Id__c,Buyer_Id__c,Reason__c,Reviewed_Amount__c FROM DG20_Work_Request__c WHERE Id=:requestId WITH SYSTEM_MODE FOR UPDATE];
        if(r.State__c!='Pending')return;
        Savepoint sp=Database.setSavepoint();
        try {
            Id target=(Id)r.Target_Id__c; Id buyer=(Id)r.Buyer_Id__c;
            authorize(r,target,buyer);
            String outcome=perform(r,target,buyer);
            update as system new DG20_Work_Request__c(Id=r.Id,State__c='Completed',Outcome__c=outcome,Finished_At__c=System.now(),Active_Key__c=null);
        } catch(Exception e) {
            Database.rollback(sp);
            System.debug(LoggingLevel.ERROR,'DG20 work request '+r.Id+' failed: '+e.getTypeName()+' '+e.getMessage());
            String message=e instanceof WorkException?e.getMessage():'Processing failed. Ask the administrator to review the request and Apex log. No financial changes committed.';
            if(message.length()>255)message=message.substring(0,255);
            update as system new DG20_Work_Request__c(Id=r.Id,State__c='Failed',Outcome__c=message,Finished_At__c=System.now(),Active_Key__c=null);
        }
    }
    private static String perform(DG20_Work_Request__c r,Id target,Id buyer){
        Account a=[SELECT Id,DuesGuard_Buyer__c FROM Account WHERE Id=:buyer WITH SYSTEM_MODE FOR UPDATE];
        require(a.DuesGuard_Buyer__c,'Not a DuesGuard buyer.');
        String op=r.Operation__c;
        if(op=='ROLLUP'){
            require(target==buyer,'Buyer changed.'); DG8Rollups.refresh(buyer);return 'Buyer balances refreshed.';
        }
        if(op=='ALLOCATE'||op=='REVERSE'){
            require(target.getSObjectType()==payment__c.SObjectType,'Wrong record type.');
            payment__c p=[SELECT Id,Buyer__c,Payment_Status__c,Payment_Date__c,Unallocated_Amount__c FROM payment__c WHERE Id=:target WITH SYSTEM_MODE FOR UPDATE];
            require(p.Buyer__c==buyer&&p.Payment_Status__c=='Cleared','Buyer changed or payment is not cleared.');
            Set<Id> related=new Set<Id>();
            if(op=='REVERSE'){
                List<Payment_Allocation__c> active=[SELECT invoice__c FROM Payment_Allocation__c WHERE payment__c=:target AND Allocation_Status__c='Active' WITH SYSTEM_MODE LIMIT 201];
                require(active.size()<=200,'More than 200 active allocations; administrator review required.');
                for(Payment_Allocation__c x:active)related.add(x.invoice__c);
                checkRecords(r.OwnerId,related,false);
                require(!String.isBlank(r.Reason__c),'Review reason required.');
                DG9FIFO.reverseNonStatutory(target,r.Reason__c);
                DG8Rollups.refresh(buyer);
                return 'Supported non-statutory payment reversed.';
            }
            if(z(p.Unallocated_Amount__c)<=0)return 'Already fully allocated; no duplicate allocations.';
            List<payment__c> earlier=[SELECT Id FROM payment__c WHERE Buyer__c=:buyer AND Payment_Status__c='Cleared' AND Unallocated_Amount__c>0 WITH SYSTEM_MODE ORDER BY Payment_Date__c,CreatedDate,Id LIMIT 1];
            require(earlier.isEmpty()||earlier[0].Id==target,'An older cleared receipt must be processed first.');
            List<Invoice__c> candidates=[SELECT Id,Statutory_Interest_Applicable__c,Payment_Due_Date__c,Last_Interest_Calculated__c,Outstanding_Amount__c,Interest_Recoverable__c FROM Invoice__c WHERE Buyer__c=:buyer AND Invoice_Status__c='Issued' AND Invoice_Date__c<=:p.Payment_Date__c WITH SYSTEM_MODE LIMIT 201];
            require(candidates.size()<=200,'More than 200 invoice candidates; administrator review required.');
            for(Invoice__c i:candidates)related.add(i.Id);
            checkRecords(r.OwnerId,related,false);
            Integer stale=0;
            for(Invoice__c i:candidates)if((z(i.Outstanding_Amount__c)>0||z(i.Interest_Recoverable__c)>0)&&i.Statutory_Interest_Applicable__c&&i.Payment_Due_Date__c!=null&&i.Payment_Due_Date__c<Date.today()&&(i.Last_Interest_Calculated__c==null||i.Last_Interest_Calculated__c.date()!=Date.today())){
                require(p.Payment_Date__c==Date.today(),'Historical statutory receipt requires reconciliation.');
                stale++;require(stale<=8,'Too many statutory recalculations in one request. Recalculate separately first.');
                DG10Interest.recalculate(i.Id);
            }
            Integer count=DG9FIFO.allocate(target);
            DG8Rollups.refresh(buyer);
            return 'Allocation rows created: '+count+'. Buyer balances refreshed.';
        }
        if(op=='REFRESH_RECOVERY'){
            require(target.getSObjectType()==Recovery_Case__c.SObjectType,'Wrong record type.');
            Recovery_Case__c c=[SELECT Buyer__c,Invoice__c FROM Recovery_Case__c WHERE Id=:target WITH SYSTEM_MODE];
            require(c.Buyer__c==buyer,'Buyer changed.');
            checkRecords(r.OwnerId,new Set<Id>{c.Invoice__c},false);
            DG13Recovery.refreshSummary(target);
            return 'Internal recovery summary refreshed.';
        }
        require(target.getSObjectType()==Invoice__c.SObjectType,'Wrong record type.');
        Invoice__c i=[SELECT Id,Buyer__c,Invoice_Status__c,Statutory_Interest_Applicable__c,Write_Off_Status__c,Requested_Principal_Write_Off__c,Requested_Interest_Write_Off__c,Principal_Written_Off__c,Interest_Written_Off__c,Outstanding_Amount__c,Accrued_Interest__c,Interest_Recoverable__c FROM Invoice__c WHERE Id=:target WITH SYSTEM_MODE FOR UPDATE];
        require(i.Buyer__c==buyer,'Buyer changed.');
        if(op=='INTEREST'){
            DG10Interest.recalculate(target);DG8Rollups.refresh(buyer);
            return 'Interest recalculated using enabled policy.';
        }
        if(op=='OPEN_RECOVERY'){
            // Fixed collections owner policy; fail if ambiguous.
            List<User> owners=[SELECT Id FROM User WHERE IsActive=true AND UserRole.DeveloperName='DG6_Collections' WITH SYSTEM_MODE LIMIT 2];
            require(owners.size()==1,'Exactly one active Collections role user required.');
            Id recovery=DG13Recovery.openForInvoice(target,owners[0].Id);
            DG13Recovery.refreshSummary(recovery);
            return 'Recovery case available; assigned to Collections.';
        }
        if(op=='POST_WRITEOFF'){
            Decimal amount=r.Reviewed_Amount__c;
            require(!String.isBlank(r.Reason__c)&&amount!=null&&amount>0,'Independent approval review is required.');
            require(i.Invoice_Status__c=='Issued'&&!i.Statutory_Interest_Applicable__c&&i.Write_Off_Status__c=='Approved'&&!Approval.isLocked(i.Id),'Requires unlocked approved non-statutory invoice.');
            require(z(i.Principal_Written_Off__c)==0&&z(i.Interest_Written_Off__c)==0&&z(i.Accrued_Interest__c)==0&&z(i.Interest_Recoverable__c)==0,'Already posted or requires statutory reconciliation.');
            require(z(i.Requested_Interest_Write_Off__c)==0&&i.Requested_Principal_Write_Off__c==amount&&amount<=z(i.Outstanding_Amount__c),'Reviewed amount mismatches request or current balance.');
            List<ProcessInstance> approvals=[SELECT Status,ProcessDefinition.DeveloperName FROM ProcessInstance WHERE TargetObjectId=:target WITH SYSTEM_MODE ORDER BY CreatedDate DESC LIMIT 1];
            require(approvals.size()==1&&approvals[0].Status=='Approved'&&approvals[0].ProcessDefinition.DeveloperName=='DG8_Writeoff_Approval','Approved process history is required.');
            update as system new Invoice__c(Id=target,Principal_Written_Off__c=amount);
            DG8Rollups.refresh(buyer);
            return 'Reviewed principal write-off posted once.';
        }
        throw new WorkException('Unsupported operation.');
    }
}
