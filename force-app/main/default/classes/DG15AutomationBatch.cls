// Admin-only orchestration. No UI/REST entry point. Scope MUST be one record.
// Existing services retain their transaction, ledger and approval-lock safeguards.
public without sharing class DG15AutomationBatch implements Database.Batchable<SObject>, Schedulable {
    public class AutomationException extends Exception {}
    private String task;
    private Boolean demoOnly;
    private Date cutoff;
    public DG15AutomationBatch(String task, Boolean allBuyers, Date cutoff) {
        if(task!='FIFO' && task!='ROLLUP' && task!='INTEREST') throw new AutomationException('Unknown task.');
        if(cutoff==null || cutoff>Date.today()) throw new AutomationException('Supply reviewed cutoff date.');
        this.task=task; this.demoOnly=(allBuyers!=true); this.cutoff=cutoff;
    }
    private static final String DEMO = ' AND ((Buyer__r.Name=\'DGDEMO26 Buyer Alpha\' AND Buyer__r.GSTIN__c=\'37AAACD0001A1ZT\') OR (Buyer__r.Name=\'DGDEMO26 Buyer Beta\' AND Buyer__r.GSTIN__c=\'37AAACD0002A1ZS\'))';
    private static final String DEMO_ACCOUNT = ' AND ((Name=\'DGDEMO26 Buyer Alpha\' AND GSTIN__c=\'37AAACD0001A1ZT\') OR (Name=\'DGDEMO26 Buyer Beta\' AND GSTIN__c=\'37AAACD0002A1ZS\'))';
    private Boolean allowed(Id buyerId) {
        Account a=[SELECT DuesGuard_Buyer__c,Name,GSTIN__c FROM Account WHERE Id=:buyerId];
        return a.DuesGuard_Buyer__c && (!demoOnly || (a.Name=='DGDEMO26 Buyer Alpha' && a.GSTIN__c=='37AAACD0001A1ZT') || (a.Name=='DGDEMO26 Buyer Beta' && a.GSTIN__c=='37AAACD0002A1ZS'));
    }
    private static Boolean ratesEnabled(){return [SELECT count() FROM DG_Interest_Policy__mdt WHERE Enabled__c=true]>0;}
    public Database.QueryLocator start(Database.BatchableContext bc){
        Date fromDay=cutoff;
        if(task=='ROLLUP') return Database.getQueryLocator('SELECT Id FROM Account WHERE DuesGuard_Buyer__c=true'+(demoOnly?DEMO_ACCOUNT:''));
        if(task=='INTEREST'){
            if(!ratesEnabled()) throw new AutomationException('No enabled interest policy. No financial updates made.');
            return Database.getQueryLocator('SELECT Id FROM Invoice__c WHERE Buyer__r.DuesGuard_Buyer__c=true AND Invoice_Status__c=\'Issued\' AND Statutory_Interest_Applicable__c=true AND Payment_Due_Date__c < TODAY AND Outstanding_Amount__c>0'+(demoOnly?DEMO:''));
        }
        return Database.getQueryLocator('SELECT Id FROM payment__c WHERE Buyer__r.DuesGuard_Buyer__c=true AND Payment_Status__c=\'Cleared\' AND Unallocated_Amount__c>0 AND Cleared_Date__c>=:fromDay'+(demoOnly?DEMO+' AND Payment_Reference_Number__c LIKE \'DG15AUTO-%\'':'')+' ORDER BY Payment_Date__c ASC, CreatedDate ASC, Id ASC');
    }
    public void execute(Database.BatchableContext bc,List<SObject> scope){
        if(scope.isEmpty())return;
        if(scope.size()!=1)throw new AutomationException('Use batch size 1.');
        Id rowId=(Id)scope[0].get('Id');
        if(task=='ROLLUP'){
            if(allowed(rowId))DG8Rollups.refresh(rowId);
            return;
        }
        if(task=='INTEREST'){
            Invoice__c i=[SELECT Buyer__c,Invoice_Status__c,Statutory_Interest_Applicable__c,Payment_Due_Date__c,Outstanding_Amount__c FROM Invoice__c WHERE Id=:rowId];
            if(!allowed(i.Buyer__c) || i.Invoice_Status__c!='Issued' || !i.Statutory_Interest_Applicable__c || i.Payment_Due_Date__c==null || i.Payment_Due_Date__c>=Date.today() || i.Outstanding_Amount__c<=0)return;
            if(!ratesEnabled())throw new AutomationException('Interest disabled.');
            DG10Interest.recalculate(rowId);DG8Rollups.refresh(i.Buyer__c);return;
        }
        payment__c p=[SELECT Buyer__c,Payment_Status__c,Payment_Date__c,Cleared_Date__c,Unallocated_Amount__c,Payment_Reference_Number__c FROM payment__c WHERE Id=:rowId];
        if(!allowed(p.Buyer__c)||p.Payment_Status__c!='Cleared'||p.Unallocated_Amount__c<=0||p.Cleared_Date__c==null||p.Cleared_Date__c<cutoff||(demoOnly&&!p.Payment_Reference_Number__c.startsWith('DG15AUTO-')))return;
        // Lock the buyer before eligibility check; existing DG9 uses the same lock order.
        Account locked=[SELECT Id FROM Account WHERE Id=:p.Buyer__c FOR UPDATE];
        // Never use unattended FIFO to allocate to statutory invoices, including mixed buyers.
        if([SELECT count() FROM Invoice__c WHERE Buyer__c=:p.Buyer__c AND Invoice_Status__c='Issued' AND Invoice_Date__c<=:p.Payment_Date__c AND Statutory_Interest_Applicable__c=true AND (Outstanding_Amount__c>0 OR Interest_Recoverable__c>0)]>0)throw new AutomationException('Statutory candidate requires reviewed allocation.');
        // Do not jump an older unallocated cleared receipt (including those outside cutoff).
        List<payment__c> first=[SELECT Id FROM payment__c WHERE Buyer__c=:p.Buyer__c AND Payment_Status__c='Cleared' AND Unallocated_Amount__c>0 ORDER BY Payment_Date__c ASC, CreatedDate ASC, Id ASC LIMIT 1];
        if(!first.isEmpty() && first[0].Id!=rowId)throw new AutomationException('Earlier unallocated receipt requires review.');
        DG9FIFO.allocate(rowId);
        DG8Rollups.refresh(p.Buyer__c);
    }
    public void finish(Database.BatchableContext bc){}
    public void execute(SchedulableContext sc){
        if([SELECT count() FROM AsyncApexJob WHERE ApexClass.Name='DG15AutomationBatch' AND JobType='BatchApex' AND Status IN ('Holding','Queued','Preparing','Processing')]>0)return;
        Database.executeBatch(new DG15AutomationBatch(task,!demoOnly,cutoff),1);
    }
}
