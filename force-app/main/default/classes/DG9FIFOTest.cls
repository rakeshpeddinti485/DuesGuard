@IsTest private class DG9FIFOTest {
 @TestSetup static void setupData(){DG7Seed.run();}
 @IsTest static void fifoAndIdempotency(){
  payment__c p=[SELECT Id FROM payment__c WHERE Payment_Reference_Number__c='DGDEMO26-PAY-01'];
  Test.startTest();
  System.assertEquals(2,DG9FIFO.allocate(p.Id));
  System.assertEquals(0,DG9FIFO.allocate(p.Id));
  Test.stopTest();
  List<Invoice__c> invs=[SELECT Principal_Paid_Amount__c,Outstanding_Amount__c FROM Invoice__c WHERE Invoice_Reference_Number__c IN ('DGDEMO26-INV-01','DGDEMO26-INV-02') ORDER BY Invoice_Date__c];
  System.assertEquals(10000,invs[0].Principal_Paid_Amount__c);
  System.assertEquals(5000,invs[1].Principal_Paid_Amount__c);
  System.assertEquals(7000,invs[1].Outstanding_Amount__c);
  System.assertEquals(2,[SELECT count() FROM Payment_Allocation__c WHERE payment__c=:p.Id]);
 }
 @IsTest static void rejectPending(){
  payment__c p=[SELECT Id FROM payment__c WHERE Payment_Reference_Number__c='DGDEMO26-PAY-02'];
  Boolean blocked=false;
  try{DG9FIFO.allocate(p.Id);}catch(DG9FIFO.AllocationException e){blocked=true;}
  System.assert(blocked);
 }
 @IsTest static void reverse(){
  payment__c p=[SELECT Id FROM payment__c WHERE Payment_Reference_Number__c='DGDEMO26-PAY-01'];
  DG9FIFO.allocate(p.Id); DG9FIFO.reverseNonStatutory(p.Id,'Synthetic test reversal');
  p=[SELECT Payment_Status__c,Principal_Allocated_Amount__c FROM payment__c WHERE Id=:p.Id];
  System.assertEquals('Reversed',p.Payment_Status__c);System.assertEquals(0,p.Principal_Allocated_Amount__c);
  System.assertEquals(2,[SELECT count() FROM Payment_Allocation__c WHERE payment__c=:p.Id AND Allocation_Status__c='Reversed']);
 }
 @IsTest static void rejectLockedInvoice(){
  payment__c p=[SELECT Id FROM payment__c WHERE Payment_Reference_Number__c='DGDEMO26-PAY-01'];
  Invoice__c i=[SELECT Id FROM Invoice__c WHERE Invoice_Reference_Number__c='DGDEMO26-INV-01'];
  Approval.LockResult lockResult=Approval.lock(i.Id);
  System.assert(lockResult.isSuccess(),'Test invoice should be locked');
  Boolean blocked=false;
  try{DG9FIFO.allocate(p.Id);}catch(DG9FIFO.AllocationException e){blocked=e.getMessage().contains('locked or pending approval');}
  System.assert(blocked,'Locked invoice must block FIFO');
  System.assertEquals(0,[SELECT count() FROM Payment_Allocation__c WHERE payment__c=:p.Id]);
  p=[SELECT Principal_Allocated_Amount__c FROM payment__c WHERE Id=:p.Id];
  System.assertEquals(0,p.Principal_Allocated_Amount__c);
 }
}
