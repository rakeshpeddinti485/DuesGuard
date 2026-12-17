// Explicit admin refresh of one buyer; later automation can call this after security testing.
public without sharing class DG8Rollups {
 public class RollupException extends Exception {}
 private static Decimal z(Decimal v){return v==null?0:v;}
 public static void refresh(Id buyerId){
  Account a=[SELECT Id,DuesGuard_Buyer__c FROM Account WHERE Id=:buyerId FOR UPDATE];
  if(!a.DuesGuard_Buyer__c)throw new RollupException('Not a DuesGuard buyer.');
  Decimal total=0,overdue=0,interest=0;Integer countLate=0;
  Map<Id,Decimal> poTotals=new Map<Id,Decimal>();
  List<Invoice__c> invs=[SELECT Purchase_Order__c,Total_Invoice_Amount__c,Outstanding_Amount__c,Interest_Recoverable__c,Days_Overdue__c FROM Invoice__c WHERE Buyer__c=:buyerId AND Invoice_Status__c='Issued' LIMIT 5001];
  if(invs.size()>5000)throw new RollupException('Large account requires batch rollup.');
  for(Invoice__c i:invs){
   total+=z(i.Outstanding_Amount__c);interest+=z(i.Interest_Recoverable__c);
   if(z(i.Days_Overdue__c)>0&&z(i.Outstanding_Amount__c)>0){overdue+=i.Outstanding_Amount__c;countLate++;}
   if(i.Purchase_Order__c!=null)poTotals.put(i.Purchase_Order__c,z(poTotals.get(i.Purchase_Order__c))+z(i.Total_Invoice_Amount__c));
  }
  List<Purchase_Order__c> orders=[SELECT Id,Total_Invoiced_Amount__c FROM Purchase_Order__c WHERE Buyer__c=:buyerId LIMIT 5001 FOR UPDATE];
  if(orders.size()>5000)throw new RollupException('Large account requires batch rollup.');
  List<Purchase_Order__c> updates=new List<Purchase_Order__c>();
  for(Purchase_Order__c po:orders){Decimal v=z(poTotals.get(po.Id));if(z(po.Total_Invoiced_Amount__c)!=v)updates.add(new Purchase_Order__c(Id=po.Id,Total_Invoiced_Amount__c=v));}
  List<AggregateResult> pay=[SELECT MAX(Payment_Date__c) lastPaid FROM payment__c WHERE Buyer__c=:buyerId AND Payment_Status__c='Cleared'];
  if(!updates.isEmpty())update updates;
  update new Account(Id=buyerId,Total_Outstanding_Amount__c=total,Total_Overdue_Amount__c=overdue,Total_Interest_Recoverable__c=interest,Overdue_Invoice_Count__c=countLate,Last_Payment_Date__c=(Date)pay[0].get('lastPaid'));
 }
}
