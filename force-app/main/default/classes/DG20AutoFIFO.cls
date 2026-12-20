// Explicitly scheduled, admin-authorized cutover. Queues only the oldest outstanding receipt per buyer.
public without sharing class DG20AutoFIFO implements Database.Batchable<SObject>, Schedulable {
    private Date cutoff;
    @TestVisible private static Boolean testTrust=false;
    public class AutoException extends Exception {}
    public DG20AutoFIFO(Date startDate){
        if(startDate==null||startDate>Date.today())throw new AutoException('Reviewed cutoff date is required.');
        cutoff=startDate;
    }
    private static void allowed(){
        if(!(Test.isRunningTest()&&testTrust)&&(!FeatureManagement.checkPermission('DG20_Worker')||!FeatureManagement.checkPermission('DG20_Finance')))
            throw new AutoException('Dedicated worker and finance permissions required.');
    }
    public Database.QueryLocator start(Database.BatchableContext bc){
        allowed();
        return Database.getQueryLocator([SELECT Id FROM payment__c WHERE Buyer__r.DuesGuard_Buyer__c=true AND Payment_Status__c='Cleared' AND Unallocated_Amount__c>0 AND Cleared_Date__c>=:cutoff WITH SYSTEM_MODE ORDER BY Payment_Date__c,CreatedDate,Id]);
    }
    public void execute(Database.BatchableContext bc,List<payment__c> scope){
        allowed();
        if(scope.size()!=1)throw new AutoException('Use scope one.');
        Id rowId=scope[0].Id;
        payment__c start=[SELECT Buyer__c FROM payment__c WHERE Id=:rowId WITH SYSTEM_MODE];
        Account a=[SELECT Id,DuesGuard_Buyer__c FROM Account WHERE Id=:start.Buyer__c WITH SYSTEM_MODE FOR UPDATE];
        payment__c p=[SELECT Id,Buyer__c,Payment_Status__c,Cleared_Date__c,Unallocated_Amount__c FROM payment__c WHERE Id=:rowId WITH SYSTEM_MODE FOR UPDATE];
        if(!a.DuesGuard_Buyer__c||p.Buyer__c!=a.Id||p.Payment_Status__c!='Cleared'||p.Cleared_Date__c==null||p.Cleared_Date__c<cutoff||p.Unallocated_Amount__c<=0)return;
        List<payment__c> first=[SELECT Id FROM payment__c WHERE Buyer__c=:a.Id AND Payment_Status__c='Cleared' AND Unallocated_Amount__c>0 WITH SYSTEM_MODE ORDER BY Payment_Date__c,CreatedDate,Id LIMIT 1];
        if(first.isEmpty()||first[0].Id!=p.Id)return;
        String textId=String.valueOf(p.Id);
        // Never silently repeat a request that failed or that already completed with surplus.
        if([SELECT COUNT() FROM DG20_Work_Request__c WHERE Target_Id__c=:textId AND Operation__c='ALLOCATE' WITH SYSTEM_MODE]>0)return;
        DG20_Work_Request__c w=new DG20_Work_Request__c(OwnerId=UserInfo.getUserId(),Target_Id__c=textId,Buyer_Id__c=String.valueOf(a.Id),Operation__c='ALLOCATE',State__c='Pending',Reason__c='Authorized automatic cleared receipt processing',Active_Key__c='ALLOCATE-'+textId);
        Database.SaveResult sr=Database.insert(w,false,AccessLevel.SYSTEM_MODE);
        if(!sr.isSuccess()){
            Boolean onlyDuplicate=true;
            for(Database.Error e:sr.getErrors())if(e.getStatusCode()!=StatusCode.DUPLICATE_VALUE)onlyDuplicate=false;
            if(!onlyDuplicate)throw new AutoException('Automatic request creation failed. Inspect request metadata and Apex job.');
        }
    }
    public void finish(Database.BatchableContext bc){}
    public void execute(SchedulableContext sc){
        allowed();
        if([SELECT COUNT() FROM AsyncApexJob WHERE ApexClass.Name='DG20AutoFIFO' AND JobType='BatchApex' AND Status IN ('Holding','Queued','Preparing','Processing') WITH SYSTEM_MODE]==0)
            Database.executeBatch(new DG20AutoFIFO(cutoff),1);
    }
}
