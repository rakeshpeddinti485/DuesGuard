@IsTest private class DG8RollupsTest {
 @IsTest static void refreshTotals(){
  DG7Seed.run();Account a=[SELECT Id FROM Account WHERE Name='DGDEMO26 Buyer Alpha'];
  DG8Rollups.refresh(a.Id);a=[SELECT Total_Outstanding_Amount__c,Total_Overdue_Amount__c,Overdue_Invoice_Count__c FROM Account WHERE Id=:a.Id];
  System.assertEquals(22000,a.Total_Outstanding_Amount__c);System.assertEquals(22000,a.Total_Overdue_Amount__c);System.assertEquals(2,a.Overdue_Invoice_Count__c);
  Purchase_Order__c po=[SELECT Total_Invoiced_Amount__c FROM Purchase_Order__c WHERE Buyer_PO_Reference__c='DGDEMO26-PO-01'];System.assertEquals(22000,po.Total_Invoiced_Amount__c);
 }
}
