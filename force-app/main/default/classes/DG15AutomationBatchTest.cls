@IsTest private class DG15AutomationBatchTest {
 @TestSetup static void seed(){DG7Seed.run();}
 private static payment__c newPayment(Id buyer, String suffix){
  payment__c p=new payment__c(Buyer__c=buyer,Payment_Reference_Number__c='DG15AUTO-'+suffix,Payment_Date__c=Date.today(),Payment_Amount__c=1000,Payment_Method__c='NEFT',Transaction_Reference__c='DG15AUTO-TX-'+suffix,Payment_Status__c='Cleared',Cleared_Date__c=Date.today(),Allocation_Preference__c='Principal First');
  insert p;return p;
 }
 @IsTest static void automaticFifo(){
  payment__c original=[SELECT Id,Buyer__c FROM payment__c WHERE Payment_Reference_Number__c='DGDEMO26-PAY-01'];
  DG9FIFO.allocate(original.Id);
  payment__c p=newPayment(original.Buyer__c,'TEST-01');
  Test.startTest();Database.executeBatch(new DG15AutomationBatch('FIFO',false,Date.today()),1);Test.stopTest();
  p=[SELECT Principal_Allocated_Amount__c,Unallocated_Amount__c FROM payment__c WHERE Id=:p.Id];
  System.assertEquals(1000,p.Principal_Allocated_Amount__c);System.assertEquals(0,p.Unallocated_Amount__c);
  System.assertEquals(1,[SELECT count() FROM Payment_Allocation__c WHERE payment__c=:p.Id]);
  Account a=[SELECT Total_Outstanding_Amount__c FROM Account WHERE Id=:original.Buyer__c];System.assertEquals(6000,a.Total_Outstanding_Amount__c);
 }
 @IsTest static void statutoryRejected(){
  Account a=[SELECT Id FROM Account WHERE Name='DGDEMO26 Buyer Beta'];payment__c p=newPayment(a.Id,'TEST-02');
  Boolean rejected=false;try{new DG15AutomationBatch('FIFO',false,Date.today()).execute(null,new List<SObject>{p});}catch(DG15AutomationBatch.AutomationException e){rejected=e.getMessage().contains('Statutory');}
  System.assert(rejected);System.assertEquals(0,[SELECT count() FROM Payment_Allocation__c WHERE payment__c=:p.Id]);
 }
 @IsTest static void rollupAndGuards(){
  Account a=[SELECT Id FROM Account WHERE Name='DGDEMO26 Buyer Alpha'];
  DG15AutomationBatch b=new DG15AutomationBatch('ROLLUP',false,Date.today());
  System.assertNotEquals(null,b.start(null));b.execute(null,new List<SObject>{a});b.execute(null,new List<SObject>());b.finish(null);
  a=[SELECT Total_Outstanding_Amount__c FROM Account WHERE Id=:a.Id];System.assertEquals(22000,a.Total_Outstanding_Amount__c);
  Boolean rejected=false;try{b.execute(null,new List<SObject>{a,a});}catch(DG15AutomationBatch.AutomationException e){rejected=true;}System.assert(rejected);
  rejected=false;try{new DG15AutomationBatch('BAD',false,Date.today());}catch(DG15AutomationBatch.AutomationException e){rejected=true;}System.assert(rejected);
  rejected=false;try{new DG15AutomationBatch('FIFO',false,null);}catch(DG15AutomationBatch.AutomationException e){rejected=true;}System.assert(rejected);
 }
 @IsTest static void interestGuard(){
  DG15AutomationBatch b=new DG15AutomationBatch('INTEREST',false,Date.today());
  Invoice__c nonStat=[SELECT Id FROM Invoice__c WHERE Invoice_Reference_Number__c='DGDEMO26-INV-01'];
  b.execute(null,new List<SObject>{nonStat});
  if([SELECT count() FROM DG_Interest_Policy__mdt WHERE Enabled__c=true]==0){
   Boolean blocked=false;try{b.start(null);}catch(DG15AutomationBatch.AutomationException e){blocked=true;}System.assert(blocked);
   Invoice__c stat=[SELECT Id FROM Invoice__c WHERE Invoice_Reference_Number__c='DGDEMO26-INV-03'];
   blocked=false;try{b.execute(null,new List<SObject>{stat});}catch(DG15AutomationBatch.AutomationException e){blocked=true;}System.assert(blocked);
  }else{System.assertNotEquals(null,b.start(null));}
 }
 @IsTest static void scheduler(){
  Account beta = [
    SELECT Id, Name FROM Account
    WHERE Name = 'DGDEMO26 Buyer Beta'
    LIMIT 1
];

beta.Name = 'DG15 Scheduler Excluded Buyer';
update beta;

Test.startTest();

String jobId = System.schedule(
    'DG15 test schedule',
    '0 0 2 * * ?',
    new DG15AutomationBatch('ROLLUP', false, Date.today())
);

System.assertNotEquals(null, jobId);

Test.stopTest();
 }
}

