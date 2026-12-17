// Conservative monthly-rest calculation; explicit administrator execution only.
public without sharing class DG10Interest {
 public class InterestException extends Exception {}
 public class Rate {
  public Date effective; public Decimal annualPercent;
  public Rate(Date d,Decimal p){effective=d;annualPercent=p;}
 }
 public class PaymentEvent {
  public Date effective;public Decimal principal;public Decimal interest;
  public PaymentEvent(Date d,Decimal p,Decimal i){effective=d;principal=p;interest=i;}
 }
 private static Decimal z(Decimal x){return x==null?0:x;}
 private static Decimal minOf(Decimal a,Decimal b){return a<b?a:b;}
 // Convention: asOf is exclusive, events applied at start of day, rests on monthly
 // anniversaries of first late day. Actual days in each rest period, 12 rests/year.
 // No further accrual after full principal settlement; accrued unpaid interest remains due.
 public static Decimal calculate(Decimal principal,Date due,Date asOf,List<Rate> rates,List<PaymentEvent> events){
  if(principal==null||principal<0||due==null||asOf==null)throw new InterestException('Invalid principal or dates.');
  Date start=due.addDays(1);
  if(start.daysBetween(asOf)>3650)throw new InterestException('History exceeds supported 10-year window.');
  if(asOf<=start)return 0;
  if(rates==null||rates.isEmpty()||rates[0].effective>start)throw new InterestException('No approved rate covering first late day.');
  Date last=null;for(Rate r:rates){if(r.effective==null||r.annualPercent==null||r.annualPercent<=0||(last!=null&&r.effective<=last))throw new InterestException('Invalid or duplicate rate schedule.');last=r.effective;}
  Map<Date,List<PaymentEvent>> byDay=new Map<Date,List<PaymentEvent>>();
  for(PaymentEvent e:events){
   if(e.effective==null||e.effective>asOf||e.principal==null||e.interest==null||e.principal<0||e.interest<0)throw new InterestException('Invalid payment history.');
   Date d=e.effective<start?start:e.effective;
   if(!byDay.containsKey(d))byDay.put(d,new List<PaymentEvent>());byDay.get(d).add(e);
  }
  Decimal balance=principal,capitalized=0,current=0,gross=0,paidInterest=0;
  Integer month=1,index=0;Date restBegin=start;Date restEnd=start.addMonths(month);
  for(Date d=start;d<=asOf;d=d.addDays(1)){
   if(d==restEnd){capitalized+=current;current=0;restBegin=restEnd;month++;restEnd=start.addMonths(month);}
   if(byDay.containsKey(d))for(PaymentEvent e:byDay.get(d)){
    if(e.principal>balance)throw new InterestException('Principal payment exceeds remaining balance.');
    balance-=e.principal;
    if(e.interest>(capitalized+current).setScale(2,RoundingMode.HALF_UP))throw new InterestException('Interest payment exceeds accrued balance as of payment day.');
    paidInterest+=e.interest;
    Decimal fromCapital=minOf(e.interest,capitalized);capitalized-=fromCapital;
    current-=minOf(e.interest-fromCapital,current);
   }
   if(d==asOf)break;
   while(index+1<rates.size()&&rates[index+1].effective<=d)index++;
   if(balance>0){Decimal daily=(balance+capitalized)*rates[index].annualPercent/1200/restBegin.daysBetween(restEnd);current+=daily;gross+=daily;}
  }
  Decimal rounded=gross.setScale(2,RoundingMode.HALF_UP);
  if(rounded<paidInterest)throw new InterestException('Calculated gross interest is less than paid interest.');
  return rounded;
 }
 @TestVisible private static List<Rate> testRates;
 public static Decimal recalculate(Id invoiceId){
  Invoice__c initial=[SELECT Buyer__c FROM Invoice__c WHERE Id=:invoiceId];
  Account buyer=[SELECT Id,DuesGuard_Buyer__c FROM Account WHERE Id=:initial.Buyer__c FOR UPDATE];
  Invoice__c i=[SELECT Id,Buyer__c,Invoice_Status__c,Statutory_Interest_Applicable__c,Payment_Due_Date__c,Total_Invoice_Amount__c,Principal_Paid_Amount__c,Interest_Paid_Amount__c,Principal_Written_Off__c,Interest_Written_Off__c,Accrued_Interest__c,Last_Interest_Calculated__c,Write_Off_Status__c FROM Invoice__c WHERE Id=:invoiceId FOR UPDATE];
  if(!buyer.DuesGuard_Buyer__c||i.Buyer__c!=buyer.Id||i.Invoice_Status__c!='Issued'||!i.Statutory_Interest_Applicable__c||i.Payment_Due_Date__c==null||i.Write_Off_Status__c=='Pending Approval'||Approval.isLocked(i.Id))throw new InterestException('Invoice not eligible or locked.');
  if(z(i.Principal_Written_Off__c)!=0||z(i.Interest_Written_Off__c)!=0)throw new InterestException('Write-off history requires manual reconciliation.');
  if(z(i.Accrued_Interest__c)>0&&i.Last_Interest_Calculated__c==null)throw new InterestException('Legacy interest without calculation timestamp. Review.');
  List<Rate> rates=new List<Rate>();
  // In-memory test-only rates. Real execution always uses enabled metadata.
  if(Test.isRunningTest() && testRates!=null){rates.addAll(testRates);}
  else{
   for(DG_Interest_Policy__mdt policy:[SELECT Effective_From__c,Bank_Rate_Percent__c,Rate_Multiplier__c,Rests_Per_Year__c,Source_Reference__c FROM DG_Interest_Policy__mdt WHERE Enabled__c=true ORDER BY Effective_From__c]){
    if(policy.Effective_From__c==null||policy.Bank_Rate_Percent__c==null||policy.Bank_Rate_Percent__c<=0||policy.Rate_Multiplier__c!=3||policy.Rests_Per_Year__c!=12||String.isBlank(policy.Source_Reference__c))throw new InterestException('Invalid enabled policy.');
    rates.add(new Rate(policy.Effective_From__c,policy.Bank_Rate_Percent__c*3));
   }
  }
  if(rates.isEmpty())throw new InterestException('Interest policy is disabled. Verify historical RBI bank rates before enabling.');
  List<PaymentEvent> events=new List<PaymentEvent>();Decimal pp=0,ip=0;
  for(Payment_Allocation__c a:[SELECT Allocation_Status__c,Effective_Payment_Date__c,Principal_Allocated_Amount__c,Interest_Allocated_Amount__c,payment__r.Payment_Status__c FROM Payment_Allocation__c WHERE invoice__c=:invoiceId]){
   if(a.Allocation_Status__c!='Active'||a.payment__r.Payment_Status__c!='Cleared')throw new InterestException('Reversal or inconsistent history requires reconciliation.');
   pp+=z(a.Principal_Allocated_Amount__c);ip+=z(a.Interest_Allocated_Amount__c);
   events.add(new PaymentEvent(a.Effective_Payment_Date__c,z(a.Principal_Allocated_Amount__c),z(a.Interest_Allocated_Amount__c)));
  }
  if(pp!=z(i.Principal_Paid_Amount__c)||ip!=z(i.Interest_Paid_Amount__c))throw new InterestException('Allocation ledger does not match invoice totals.');
  Decimal gross=calculate(i.Total_Invoice_Amount__c,i.Payment_Due_Date__c,Date.today(),rates,events);
  if(gross<ip)throw new InterestException('Interest paid exceeds recalculation.');
  update new Invoice__c(Id=i.Id,Accrued_Interest__c=gross,Last_Interest_Calculated__c=System.now());
  return gross;
 }
}
