@IsTest private class DG7SeedTest {
 @IsTest static void seedIsRepeatable(){
  DG7Seed.run(); DG7Seed.run();
  System.assertEquals(2,[SELECT count() FROM Account WHERE Name LIKE 'DGDEMO26 Buyer%']);
  System.assertEquals(4,[SELECT count() FROM Invoice__c WHERE Invoice_Reference_Number__c LIKE 'DGDEMO26-%']);
  System.assertEquals(2,[SELECT count() FROM payment__c WHERE Payment_Reference_Number__c LIKE 'DGDEMO26-%']);
  System.assertEquals(1,[SELECT count() FROM Recovery_Case__c WHERE Case_Subject__c LIKE 'DGDEMO26-%']);
 }
}
