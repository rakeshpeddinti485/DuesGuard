// Administrative-only recovery operations. No external messages, filing or legal actions.
public without sharing class DG13Recovery {
    public class RecoveryException extends Exception {}
    private static Decimal z(Decimal x){return x==null?0:x;}
    public static Id openForInvoice(Id invoiceId,Id ownerId){
        Invoice__c i=[SELECT Id,Buyer__c,Invoice_Status__c,Payment_Due_Date__c,Outstanding_Amount__c,Interest_Recoverable__c,Days_Overdue__c,Invoice_Reference_Number__c FROM Invoice__c WHERE Id=:invoiceId WITH SYSTEM_MODE FOR UPDATE];
        if(i.Invoice_Status__c!='Issued'||i.Payment_Due_Date__c==null||z(i.Days_Overdue__c)<=0||z(i.Outstanding_Amount__c)<=0)throw new RecoveryException('Requires an issued overdue invoice with outstanding principal.');
        if(Approval.isLocked(i.Id))throw new RecoveryException('Invoice is approval locked.');
        List<Recovery_Case__c> active=[SELECT Id,Buyer__c FROM Recovery_Case__c WHERE Invoice__c=:invoiceId AND Case_Status__c!='Closed' WITH SYSTEM_MODE LIMIT 2];
        if(active.size()>1)throw new RecoveryException('Multiple active cases require manual reconciliation.');
        if(active.size()==1){if(active[0].Buyer__c!=i.Buyer__c)throw new RecoveryException('Buyer mismatch.');return active[0].Id;}
        Recovery_Case__c r=new Recovery_Case__c(Buyer__c=i.Buyer__c,Invoice__c=i.Id,OwnerId=ownerId,Case_Subject__c='Recovery review: '+i.Invoice_Reference_Number__c,Active_Case_Key__c=String.valueOf(i.Id),Case_Status__c='Open',Priority__c=z(i.Days_Overdue__c)>=45?'High':'Medium',Escalation_Stage__c='Initial Recovery',Recovery_Reason__c='Payment Overdue',Case_Opened_Date__c=Date.today(),Next_Action_Date__c=Date.today().addDays(1),Next_Action_Details__c='Review balance, payment history and evidence with Collections.',Principal_At_Opening__c=z(i.Outstanding_Amount__c),Interest_At_Opening__c=z(i.Interest_Recoverable__c),Due_Date_At_Opening__c=i.Payment_Due_Date__c);
        insert as system r;return r.Id;
    }
    public static void refreshSummary(Id caseId){
        Recovery_Case__c r=[SELECT Id,Name,Buyer__c,Invoice__c,Case_Status__c,Escalation_Stage__c,Priority__c,Case_Opened_Date__c,Next_Action_Date__c,Current_Outstanding_Principal__c,Current_Recoverable_Interest__c,Days_Overdue__c,Invoice_Due_Date__c,Statutory_Interest_Applicable__c FROM Recovery_Case__c WHERE Id=:caseId WITH SYSTEM_MODE FOR UPDATE];
        if(r.Case_Status__c=='Closed')throw new RecoveryException('Closed case history is not rewritten.');
        if(Approval.isLocked(r.Id))throw new RecoveryException('Recovery case is approval locked.');
        Invoice__c i=[SELECT Invoice_Reference_Number__c,Buyer__c,Dispute_Status__c,Write_Off_Status__c FROM Invoice__c WHERE Id=:r.Invoice__c WITH SYSTEM_MODE];
        if(i.Buyer__c!=r.Buyer__c)throw new RecoveryException('Buyer mismatch.');
        Integer logs=[SELECT COUNT() FROM Follow_up_Log__c WHERE Recovery_Case__c=:caseId WITH SYSTEM_MODE];
        String recommendation=z(r.Current_Outstanding_Principal__c)==0?'Review settlement and any remaining interest before closing.':(z(r.Days_Overdue__c)>=45?'Escalate for internal manager review; verify eligibility, dates and evidence.':'Review collection follow-up and payment commitment.');
        String summary='DUESGUARD INTERNAL RECOVERY REVIEW - '+String.valueOf(Date.today())+'\nCase: '+r.Name+' | Invoice: '+i.Invoice_Reference_Number__c+'\nStatus: '+r.Case_Status__c+' | Stage: '+r.Escalation_Stage__c+' | Priority: '+r.Priority__c+'\nDue date: '+String.valueOf(r.Invoice_Due_Date__c)+' | Days overdue: '+String.valueOf(z(r.Days_Overdue__c))+'\nOutstanding principal: '+String.valueOf(z(r.Current_Outstanding_Principal__c))+'\nRecorded recoverable interest: '+String.valueOf(z(r.Current_Recoverable_Interest__c))+' (not a verified legal amount)\nStatutory flag: '+String.valueOf(r.Statutory_Interest_Applicable__c)+' | Dispute: '+i.Dispute_Status__c+' | Write-off: '+i.Write_Off_Status__c+'\nCase-linked follow-ups: '+String.valueOf(logs)+' | Next action: '+String.valueOf(r.Next_Action_Date__c)+'\nSuggested internal action: '+recommendation+'\nNo notice sent or legal filing performed. Confirm supplier eligibility, supporting documents and verified interest policy before any external action.';
        update as system new Recovery_Case__c(Id=r.Id,Recovery_Case_Summary__c=summary,Last_Summary_Generated__c=System.now());
    }
}
