// Synthetic demo data only. Invoked explicitly by an administrator.
public without sharing class DG7Seed {
    public class SeedException extends Exception {}
    public static final String PREFIX='DGDEMO26-';
    public static void run() {
        Set<String> gsts=new Set<String>{'37AAACD0001A1ZT','37AAACD0002A1ZS'};
        Set<String> refs=new Set<String>{PREFIX+'INV-01',PREFIX+'INV-02',PREFIX+'INV-03',PREFIX+'INV-04'};
        Set<String> poRefs=new Set<String>{PREFIX+'PO-01',PREFIX+'PO-02'};
        Set<String> payRefs=new Set<String>{PREFIX+'PAY-01',PREFIX+'PAY-02'};
        Set<String> accountNames=new Set<String>{'DGDEMO26 Buyer Alpha','DGDEMO26 Buyer Beta'};
        List<Account> existing=[SELECT Id,Name,GSTIN__c,DuesGuard_Buyer__c FROM Account WHERE GSTIN__c IN :gsts OR Name IN :accountNames];
        Integer ic=[SELECT count() FROM Invoice__c WHERE Invoice_Reference_Number__c IN :refs];
        Integer pc=[SELECT count() FROM Purchase_Order__c WHERE Buyer_PO_Reference__c IN :poRefs];
        Integer payc=[SELECT count() FROM payment__c WHERE Payment_Reference_Number__c IN :payRefs];
        if (!existing.isEmpty() || ic+pc+payc>0) {
            if(existing.size()==2 && ic==4 && pc==2 && payc==2){
                for(Account a:existing) if(!a.DuesGuard_Buyer__c || !accountNames.contains(a.Name) || !gsts.contains(a.GSTIN__c)) throw new SeedException('Existing buyer does not match the demo inventory.');
                System.debug('DG7 existing demo anchors found. No data changed. Verify related logs/cases separately.'); return;
            }
            throw new SeedException('Partial seed or reference collision. No records created. Review existing demo references.');
        }
        Date today=Date.today();
        List<Account> buyers=new List<Account>{
            new Account(Name='DGDEMO26 Buyer Alpha',GSTIN__c='37AAACD0001A1ZT',DuesGuard_Buyer__c=true,Buyer_Status__c='Active',Written_Payment_Agreement__c=true,Credit_Terms_Days__c=30,Collections_Email__c='alpha@example.com'),
            new Account(Name='DGDEMO26 Buyer Beta',GSTIN__c='37AAACD0002A1ZS',DuesGuard_Buyer__c=true,Buyer_Status__c='Active',Written_Payment_Agreement__c=true,Credit_Terms_Days__c=30,Collections_Email__c='beta@example.com')};
        insert buyers;
        List<Purchase_Order__c> orders=new List<Purchase_Order__c>();
        for(Integer j=0;j<2;j++) orders.add(new Purchase_Order__c(Buyer__c=buyers[j].Id,Buyer_PO_Reference__c=PREFIX+'PO-0'+String.valueOf(j+1),Order_Date__c=today.addDays(-100),Expected_Delivery_Date__c=today.addDays(-90),Actual_Delivery_Date__c=today.addDays(-90),Order_Status__c='Delivered',Order_Subtotal__c=50000,Tax_Amount__c=0,Written_Payment_Agreement__c=true,Credit_Terms_Days__c=30,Order_Description__c='Synthetic project demonstration'));
        insert orders;
        List<Invoice__c> invs=new List<Invoice__c>();
        List<Decimal> amounts=new List<Decimal>{10000,12000,16000,18000};
        for(Integer j=0;j<4;j++){
            Integer buyerIndex=j<2?0:1;
            Date d=today.addDays(-90+j*7);
            Invoice__c i=new Invoice__c(Buyer__c=buyers[buyerIndex].Id,Purchase_Order__c=orders[buyerIndex].Id,Invoice_Reference_Number__c=PREFIX+'INV-0'+String.valueOf(j+1),Invoice_Date__c=d,Delivery_Date__c=d,Acceptance_Date__c=d,Written_Payment_Agreement__c=true,Credit_Terms_Days__c=30,Statutory_Interest_Applicable__c=(j>=2),Invoice_Status__c='Issued',Invoice_Subtotal__c=amounts[j],Tax_Amount__c=0);
            if(j<2)i.Non_Statutory_Due_Date__c=d.addDays(30);
            invs.add(i);
        }
        insert invs;
        insert new List<payment__c>{
            new payment__c(Buyer__c=buyers[0].Id,Payment_Reference_Number__c=PREFIX+'PAY-01',Payment_Date__c=today,Payment_Amount__c=15000,Payment_Method__c='NEFT',Transaction_Reference__c=PREFIX+'TX-01',Payment_Status__c='Cleared',Cleared_Date__c=today,Allocation_Preference__c='Principal First',Payment_Notes__c='Synthetic FIFO demonstration'),
            new payment__c(Buyer__c=buyers[1].Id,Payment_Reference_Number__c=PREFIX+'PAY-02',Payment_Date__c=today,Payment_Amount__c=8000,Payment_Method__c='NEFT',Transaction_Reference__c=PREFIX+'TX-02',Payment_Status__c='Pending',Allocation_Preference__c='Principal First',Payment_Notes__c='Synthetic pending receipt')};
        Id firstId=invs[0].Id;
        Invoice__c first=[SELECT Id,Payment_Due_Date__c,Outstanding_Amount__c,Interest_Recoverable__c FROM Invoice__c WHERE Id=:firstId];
        insert new Recovery_Case__c(Buyer__c=buyers[0].Id,Invoice__c=first.Id,Case_Subject__c=PREFIX+'REC-01',Active_Case_Key__c=String.valueOf(first.Id),Case_Status__c='Open',Priority__c='High',Recovery_Reason__c='Payment Overdue',Escalation_Stage__c='Initial Recovery',Case_Opened_Date__c=today,Next_Action_Date__c=today.addDays(1),Next_Action_Details__c='Review synthetic outstanding balance',Principal_At_Opening__c=first.Outstanding_Amount__c,Interest_At_Opening__c=first.Interest_Recoverable__c,Due_Date_At_Opening__c=first.Payment_Due_Date__c);
        insert new Follow_up_Log__c(Buyer__c=buyers[0].Id,Invoice__c=first.Id,Follow_Up_Type__c='Manual Follow-up',Communication_Channel__c='Phone Call',Follow_Up_Status__c='Scheduled',Scheduled_Date_and_Time__c=System.now().addDays(1),Follow_Up_Outcome__c='Awaiting Response',Follow_Up_Notes__c=PREFIX+'FUP-01 synthetic follow-up');
        System.debug('DG7 inserted 2 buyers, 2 POs, 4 invoices, 2 payments, 1 recovery case, 1 follow-up.');
    }
}
