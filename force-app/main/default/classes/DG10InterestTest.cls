@IsTest private class DG10InterestTest {
 @IsTest static void monthlyCompound(){
  Date due=Date.newInstance(2026,1,31);
  List<DG10Interest.Rate> rates=new List<DG10Interest.Rate>{new DG10Interest.Rate(due,18)};
  List<DG10Interest.PaymentEvent> events=new List<DG10Interest.PaymentEvent>();
  System.assertEquals(150.00,DG10Interest.calculate(10000,due,Date.newInstance(2026,3,1),rates,events));
  System.assertEquals(302.25,DG10Interest.calculate(10000,due,Date.newInstance(2026,4,1),rates,events));
  events.add(new DG10Interest.PaymentEvent(Date.newInstance(2026,3,1),5000,0));
  System.assertEquals(227.25,DG10Interest.calculate(10000,due,Date.newInstance(2026,4,1),rates,events));
 }
 @IsTest static void missingRate(){
  Boolean blocked=false;try{DG10Interest.calculate(10000,Date.today().addDays(-30),Date.today(),new List<DG10Interest.Rate>(),new List<DG10Interest.PaymentEvent>());}catch(DG10Interest.InterestException e){blocked=true;}System.assert(blocked);
 }
 @IsTest static void rateChangeAndPaidBeforeDue(){
  Date due=Date.newInstance(2026,1,31);
  List<DG10Interest.Rate> rates=new List<DG10Interest.Rate>{new DG10Interest.Rate(due,12),new DG10Interest.Rate(Date.newInstance(2026,2,15),24)};
  System.assertEquals(150.00,DG10Interest.calculate(10000,due,Date.newInstance(2026,3,1),rates,new List<DG10Interest.PaymentEvent>()));
  System.assertEquals(0,DG10Interest.calculate(10000,due,Date.newInstance(2026,3,1),rates,new List<DG10Interest.PaymentEvent>{new DG10Interest.PaymentEvent(due,10000,0)}));
 }
 @IsTest static void recalculateAndRepeat(){
  DG7Seed.run();
  Invoice__c i=[SELECT Id,Payment_Due_Date__c,Total_Invoice_Amount__c FROM Invoice__c WHERE Invoice_Reference_Number__c='DGDEMO26-INV-03'];
  DG10Interest.testRates=new List<DG10Interest.Rate>{new DG10Interest.Rate(i.Payment_Due_Date__c,18)};
  Decimal expected=DG10Interest.calculate(i.Total_Invoice_Amount__c,i.Payment_Due_Date__c,Date.today(),DG10Interest.testRates,new List<DG10Interest.PaymentEvent>());
  System.assert(expected>0,'Seed statutory invoice must be overdue');
  System.assertEquals(expected,DG10Interest.recalculate(i.Id));
  System.assertEquals(expected,DG10Interest.recalculate(i.Id),'Recalculation must not double count');
  i=[SELECT Accrued_Interest__c,Last_Interest_Calculated__c FROM Invoice__c WHERE Id=:i.Id];
  System.assertEquals(expected,i.Accrued_Interest__c);
  System.assertNotEquals(null,i.Last_Interest_Calculated__c);
 }
 @IsTest static void rejectNonStatutoryAndMissingPolicy(){
  DG7Seed.run();
  Invoice__c nonStat=[SELECT Id FROM Invoice__c WHERE Invoice_Reference_Number__c='DGDEMO26-INV-01'];
  Invoice__c statutory=[SELECT Id FROM Invoice__c WHERE Invoice_Reference_Number__c='DGDEMO26-INV-03'];
  DG10Interest.testRates=new List<DG10Interest.Rate>();
  Boolean blocked=false;
  try{DG10Interest.recalculate(nonStat.Id);}catch(DG10Interest.InterestException e){blocked=e.getMessage().contains('not eligible');}
  System.assert(blocked,'Nonstatutory invoice must be rejected');
  blocked=false;
  try{DG10Interest.recalculate(statutory.Id);}catch(DG10Interest.InterestException e){blocked=e.getMessage().contains('policy is disabled');}
  System.assert(blocked,'Missing approved rates must prevent recalculation');
 }
 @IsTest static void invalidPaymentHistory(){
  Date due=Date.newInstance(2026,1,31);
  List<DG10Interest.Rate> rates=new List<DG10Interest.Rate>{new DG10Interest.Rate(due,18)};
  Boolean blocked=false;
  try{DG10Interest.calculate(10000,due,Date.newInstance(2026,3,1),rates,new List<DG10Interest.PaymentEvent>{new DG10Interest.PaymentEvent(due,11000,0)});}catch(DG10Interest.InterestException e){blocked=true;}
  System.assert(blocked,'Excess principal must be rejected');
 }
}
