// Internal case preparation only. No notices or legal filing. Opt-in cutoff and overdue threshold.
public without sharing class DG20RecoveryBatch implements Database.Batchable<SObject>, Schedulable {
    private Date cutoff;
    private Integer days;
    @TestVisible private static Id testOwner;
    public class RecoveryBatchException extends Exception {}
    public DG20RecoveryBatch(Date cutoffDate,Integer overdueDays){
        if(cutoffDate==null||cutoffDate>Date.today()||overdueDays==null||overdueDays<1||overdueDays>365)
            throw new RecoveryBatchException('Reviewed invoice cutoff and overdue threshold required.');
        cutoff=cutoffDate;days=overdueDays;
    }
    private static void allowed(){
        if(!(Test.isRunningTest()&&testOwner!=null)&&!FeatureManagement.checkPermission('DG20_Worker'))
            throw new RecoveryBatchException('Worker permission required.');
    }
    public Database.QueryLocator start(Database.BatchableContext bc){
        allowed();
        return Database.getQueryLocator([SELECT Id FROM Invoice__c WHERE Buyer__r.DuesGuard_Buyer__c=true AND Invoice_Status__c='Issued' AND Invoice_Date__c>=:cutoff AND Days_Overdue__c>=:days AND Outstanding_Amount__c>0 AND Id NOT IN (SELECT Invoice__c FROM Recovery_Case__c WHERE Invoice__c!=null) WITH SYSTEM_MODE]);
    }
    public void execute(Database.BatchableContext bc,List<Invoice__c> scope){
        allowed();
        if(scope.size()!=1)throw new RecoveryBatchException('Use scope one.');
        Id rowId=scope[0].Id;
        Invoice__c original=[SELECT Buyer__c FROM Invoice__c WHERE Id=:rowId WITH SYSTEM_MODE];
        Account a=[SELECT Id,DuesGuard_Buyer__c FROM Account WHERE Id=:original.Buyer__c WITH SYSTEM_MODE FOR UPDATE];
        Invoice__c i=[SELECT Id,Buyer__c,Invoice_Status__c,Invoice_Date__c,Days_Overdue__c,Outstanding_Amount__c FROM Invoice__c WHERE Id=:rowId WITH SYSTEM_MODE FOR UPDATE];
        if(!a.DuesGuard_Buyer__c||i.Buyer__c!=a.Id||i.Invoice_Status__c!='Issued'||i.Invoice_Date__c<cutoff||i.Days_Overdue__c<days||i.Outstanding_Amount__c<=0)return;
        if([SELECT COUNT() FROM Recovery_Case__c WHERE Invoice__c=:i.Id WITH SYSTEM_MODE]>0)return;
        Id owner;
        if(Test.isRunningTest()&&testOwner!=null)owner=testOwner;
        else{
            List<User> owners=[SELECT Id FROM User WHERE IsActive=true AND UserRole.DeveloperName='DG6_Collections' WITH SYSTEM_MODE LIMIT 2];
            if(owners.size()!=1)throw new RecoveryBatchException('Exactly one active Collections role user required.');
            owner=owners[0].Id;
        }
        Id c=DG13Recovery.openForInvoice(i.Id,owner);
        DG13Recovery.refreshSummary(c);
    }
    public void finish(Database.BatchableContext bc){}
    public void execute(SchedulableContext sc){
        allowed();
        if([SELECT COUNT() FROM AsyncApexJob WHERE ApexClass.Name='DG20RecoveryBatch' AND JobType='BatchApex' AND Status IN ('Holding','Queued','Preparing','Processing') WITH SYSTEM_MODE]==0)
            Database.executeBatch(new DG20RecoveryBatch(cutoff,days),1);
    }
}
