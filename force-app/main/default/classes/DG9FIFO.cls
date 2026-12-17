// Administrator-run service; no user-facing entry point. One payment per transaction.
public without sharing class DG9FIFO {
    public class AllocationException extends Exception {}
    private static Decimal z(Decimal v){return v==null?0:v;}
    private static Decimal smaller(Decimal a,Decimal b){return a<b?a:b;}
    private static Decimal positive(Decimal v){return v>0?v:0;}
    private static payment__c lockPayment(Id paymentId){
        payment__c beforeLock=[SELECT Id,Buyer__c FROM payment__c WHERE Id=:paymentId];
        Account buyer=[SELECT Id,DuesGuard_Buyer__c FROM Account WHERE Id=:beforeLock.Buyer__c FOR UPDATE];
        if(!buyer.DuesGuard_Buyer__c)throw new AllocationException('Not a DuesGuard buyer.');
        payment__c p=[SELECT Id,Buyer__c,Payment_Date__c,Payment_Status__c,Payment_Amount__c,Allocation_Preference__c,Principal_Allocated_Amount__c,Interest_Allocated_Amount__c,Cleared_Date__c FROM payment__c WHERE Id=:paymentId FOR UPDATE];
        if(p.Buyer__c!=buyer.Id || p.Payment_Status__c!='Cleared')throw new AllocationException('Payment must be cleared and buyer unchanged.');
        return p;
    }
    private static void checkPayment(payment__c p,List<Payment_Allocation__c> rows){
        Decimal principal=0,interest=0;
        for(Payment_Allocation__c a:rows)if(a.Allocation_Status__c=='Active'){principal+=z(a.Principal_Allocated_Amount__c);interest+=z(a.Interest_Allocated_Amount__c);}
        if(principal!=z(p.Principal_Allocated_Amount__c)||interest!=z(p.Interest_Allocated_Amount__c)||principal+interest>p.Payment_Amount__c)throw new AllocationException('Payment totals disagree with allocation ledger. Reconcile first.');
    }
    private static void checkInvoices(List<Invoice__c> invoices){
        Set<Id> ids=new Map<Id,Invoice__c>(invoices).keySet();
        Map<Id,AggregateResult> totals=new Map<Id,AggregateResult>();
        for(AggregateResult ar:[SELECT invoice__c inv,SUM(Principal_Allocated_Amount__c) principal,SUM(Interest_Allocated_Amount__c) interest FROM Payment_Allocation__c WHERE invoice__c IN :ids AND Allocation_Status__c='Active' GROUP BY invoice__c])totals.put((Id)ar.get('inv'),ar);
        for(Invoice__c i:invoices){
            AggregateResult ar=totals.get(i.Id);
            Decimal pp=ar==null?0:z((Decimal)ar.get('principal'));
            Decimal ip=ar==null?0:z((Decimal)ar.get('interest'));
            if(pp!=z(i.Principal_Paid_Amount__c)||ip!=z(i.Interest_Paid_Amount__c))throw new AllocationException('Invoice ledger mismatch: '+i.Id);
        }
    }
    public static Integer allocate(Id paymentId){
        Savepoint sp=Database.setSavepoint();
        try{
            payment__c p=lockPayment(paymentId);
            List<Payment_Allocation__c> existing=[SELECT Id,Allocation_Status__c,Allocation_Sequence__c,Principal_Allocated_Amount__c,Interest_Allocated_Amount__c FROM Payment_Allocation__c WHERE payment__c=:p.Id FOR UPDATE];
            checkPayment(p,existing);
            Decimal remaining=p.Payment_Amount__c-z(p.Principal_Allocated_Amount__c)-z(p.Interest_Allocated_Amount__c);
            if(remaining<=0)return 0;
            Integer seq=0;for(Payment_Allocation__c a:existing){if(a.Allocation_Sequence__c!=null && a.Allocation_Sequence__c>seq)seq=a.Allocation_Sequence__c.intValue();}
            // Lock candidates first, then read the locked rows in deterministic FIFO order.
            List<Invoice__c> locked=[SELECT Id FROM Invoice__c WHERE Buyer__c=:p.Buyer__c AND Invoice_Status__c='Issued' AND Invoice_Date__c<=:p.Payment_Date__c LIMIT 501 FOR UPDATE];
            if(locked.size()>500)throw new AllocationException('More than 500 candidate invoices. Use a reviewed batch allocation plan.');
            Set<Id> ids=new Map<Id,Invoice__c>(locked).keySet();
            List<Invoice__c> candidates=[SELECT Id,Invoice_Date__c,Payment_Due_Date__c,Outstanding_Amount__c,Interest_Recoverable__c,Principal_Paid_Amount__c,Interest_Paid_Amount__c,Principal_Settlement_Date__c,Statutory_Interest_Applicable__c,Last_Interest_Calculated__c,Write_Off_Status__c FROM Invoice__c WHERE Id IN :ids ORDER BY Invoice_Date__c ASC,Id ASC];
            checkInvoices(candidates);
            List<Payment_Allocation__c> allocations=new List<Payment_Allocation__c>();
            List<Invoice__c> updates=new List<Invoice__c>();
            Decimal totalPrincipal=0,totalInterest=0;
            String pref=p.Allocation_Preference__c;
            Set<String> preferences=new Set<String>{'Principal First','Interest First','Principal Only','Interest Only'};
            if(!preferences.contains(pref))throw new AllocationException('Unknown allocation preference.');
            for(Invoice__c i:candidates){
                if(remaining<=0)break;
                Decimal principal=positive(z(i.Outstanding_Amount__c)),interest=positive(z(i.Interest_Recoverable__c));
                if(principal==0 && interest==0)continue;
                if(i.Write_Off_Status__c=='Pending Approval'||Approval.isLocked(i.Id))throw new AllocationException('FIFO candidate is locked or pending approval: '+i.Id);
                if(i.Statutory_Interest_Applicable__c && i.Payment_Due_Date__c!=null && i.Payment_Due_Date__c<Date.today()){
                    if(p.Payment_Date__c!=Date.today()||i.Last_Interest_Calculated__c==null||i.Last_Interest_Calculated__c.date()!=Date.today())throw new AllocationException('Overdue statutory invoice needs a current interest run and same-day payment. Historical statutory allocation requires reconciliation.');
                }
                if(!i.Statutory_Interest_Applicable__c && interest>0)throw new AllocationException('Nonstatutory invoice contains interest. Review.');
                Decimal takeP=0,takeI=0;
                if(pref=='Interest First'||pref=='Interest Only'){
                    takeI=smaller(remaining,interest);remaining-=takeI;
                    if(pref!='Interest Only'){takeP=smaller(remaining,principal);remaining-=takeP;}
                }else{
                    takeP=smaller(remaining,principal);remaining-=takeP;
                    if(pref!='Principal Only'){takeI=smaller(remaining,interest);remaining-=takeI;}
                }
                if(takeP+takeI==0)continue;
                seq++;
                allocations.add(new Payment_Allocation__c(payment__c=p.Id,invoice__c=i.Id,Allocation_Status__c='Active',Allocation_Sequence__c=seq,Allocation_Key__c=String.valueOf(p.Id)+'-'+String.valueOf(seq),Allocation_Preference__c=pref,Principal_Allocated_Amount__c=takeP,Interest_Allocated_Amount__c=takeI,Allocation_Date__c=System.now(),Effective_Payment_Date__c=p.Payment_Date__c));
                Invoice__c change=new Invoice__c(Id=i.Id,Principal_Paid_Amount__c=z(i.Principal_Paid_Amount__c)+takeP,Interest_Paid_Amount__c=z(i.Interest_Paid_Amount__c)+takeI);
                if(takeP>0 && takeP==principal)change.Principal_Settlement_Date__c=p.Payment_Date__c;
                updates.add(change);totalPrincipal+=takeP;totalInterest+=takeI;
            }
            if(allocations.isEmpty())return 0;
            // Existing insertion validation rules see original available balances.
            insert allocations;
            update updates;
            update new payment__c(Id=p.Id,Principal_Allocated_Amount__c=z(p.Principal_Allocated_Amount__c)+totalPrincipal,Interest_Allocated_Amount__c=z(p.Interest_Allocated_Amount__c)+totalInterest,Last_Allocation_Date__c=System.now());
            return allocations.size();
        }catch(Exception e){Database.rollback(sp);throw e;}
    }
    public static void reverseNonStatutory(Id paymentId,String reason){
        if(String.isBlank(reason))throw new AllocationException('Reversal reason required.');
        Savepoint sp=Database.setSavepoint();
        try{
            payment__c p=lockPayment(paymentId);
            List<Payment_Allocation__c> allRows=[SELECT Id,invoice__c,Allocation_Status__c,Principal_Allocated_Amount__c,Interest_Allocated_Amount__c FROM Payment_Allocation__c WHERE payment__c=:p.Id FOR UPDATE];
            checkPayment(p,allRows);
            Set<Id> ids=new Set<Id>();for(Payment_Allocation__c a:allRows)if(a.Allocation_Status__c=='Active')ids.add(a.invoice__c);
            List<Invoice__c> invs=[SELECT Id,Statutory_Interest_Applicable__c,Principal_Paid_Amount__c,Interest_Paid_Amount__c,Write_Off_Status__c,Principal_Written_Off__c,Interest_Written_Off__c FROM Invoice__c WHERE Id IN :ids FOR UPDATE];
            checkInvoices(invs);
            Map<Id,Invoice__c> changes=new Map<Id,Invoice__c>(invs);
            for(Invoice__c i:invs)if(i.Statutory_Interest_Applicable__c||i.Write_Off_Status__c=='Pending Approval'||Approval.isLocked(i.Id)||z(i.Principal_Written_Off__c)>0||z(i.Interest_Written_Off__c)>0)throw new AllocationException('Statutory, write-off or locked invoice reversal requires separate reconciliation.');
            List<Payment_Allocation__c> reversed=new List<Payment_Allocation__c>();
            for(Payment_Allocation__c a:allRows)if(a.Allocation_Status__c=='Active'){
                Invoice__c i=changes.get(a.invoice__c);
                i.Principal_Paid_Amount__c=z(i.Principal_Paid_Amount__c)-z(a.Principal_Allocated_Amount__c);
                i.Interest_Paid_Amount__c=z(i.Interest_Paid_Amount__c)-z(a.Interest_Allocated_Amount__c);
                if(z(a.Principal_Allocated_Amount__c)>0)i.Principal_Settlement_Date__c=null;
                reversed.add(new Payment_Allocation__c(Id=a.Id,Allocation_Status__c='Reversed',Reversal_Date__c=Date.today(),Reversal_Reason__c=reason));
            }
            if(!reversed.isEmpty())update reversed;
            if(!invs.isEmpty())update invs;
            update new payment__c(Id=p.Id,Payment_Status__c='Reversed',Reversal_Date__c=Date.today(),Reversal_Reason__c=reason,Principal_Allocated_Amount__c=0,Interest_Allocated_Amount__c=0,Last_Allocation_Date__c=System.now());
        }catch(Exception e){Database.rollback(sp);throw e;}
    }
}
