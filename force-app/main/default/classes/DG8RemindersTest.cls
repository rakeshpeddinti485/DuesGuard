@IsTest private class DG8RemindersTest {
 private static DG_Reminder_Policy__mdt policy(Boolean enabled){
  return new DG_Reminder_Policy__mdt(Enabled__c=enabled,First_Day__c=30,Second_Day__c=40,Third_Day__c=45,Overdue_Repeat_Days__c=15);
 }
 @IsTest static void scheduleTest(){
  DG7Seed.run();DG8Reminders.testOwner=UserInfo.getUserId();
  DG8Reminders.testPolicy=policy(true);
  Invoice__c i=[SELECT Id,Non_Statutory_Due_Date__c FROM Invoice__c WHERE Invoice_Reference_Number__c='DGDEMO26-INV-01'];
  i.Non_Statutory_Due_Date__c=Date.today();update i;
  DG8Reminders job=new DG8Reminders();job.execute(null,new List<Invoice__c>{i});job.execute(null,new List<Invoice__c>{i});
  System.assertEquals(1,[SELECT count() FROM Follow_up_Log__c WHERE Invoice__c=:i.Id AND Reminder_Milestone__c='Due Date']);
 }
 @IsTest static void overdueAndPreDue(){
  DG7Seed.run();DG8Reminders.testOwner=UserInfo.getUserId();
  DG8Reminders.testPolicy=policy(true);
  Invoice__c late=[SELECT Id,Buyer__c,Purchase_Order__c,Non_Statutory_Due_Date__c FROM Invoice__c WHERE Invoice_Reference_Number__c='DGDEMO26-INV-01'];
  late.Non_Statutory_Due_Date__c=Date.today().addDays(-15);update late;
  Date d=Date.today().addDays(-30);
  Invoice__c upcoming=new Invoice__c(Buyer__c=late.Buyer__c,Purchase_Order__c=late.Purchase_Order__c,Invoice_Reference_Number__c='DGTEST-REMINDER-PRE',Invoice_Date__c=d,Delivery_Date__c=d,Acceptance_Date__c=d,Written_Payment_Agreement__c=true,Credit_Terms_Days__c=30,Statutory_Interest_Applicable__c=false,Invoice_Status__c='Issued',Invoice_Subtotal__c=1000,Tax_Amount__c=0,Non_Statutory_Due_Date__c=Date.today().addDays(1));
  insert upcoming;
  DG8Reminders job=new DG8Reminders();job.execute(null,new List<Invoice__c>{late,upcoming});
  System.assertEquals(1,[SELECT count() FROM Follow_up_Log__c WHERE Invoice__c=:late.Id AND Reminder_Milestone__c='Overdue Reminder']);
  System.assertEquals(1,[SELECT count() FROM Follow_up_Log__c WHERE Invoice__c=:upcoming.Id AND Reminder_Milestone__c='Day 30']);
 }
 @IsTest static void disabledPolicy(){
  DG7Seed.run();DG8Reminders.testOwner=UserInfo.getUserId();DG8Reminders.testPolicy=policy(false);
  Invoice__c i=[SELECT Id FROM Invoice__c WHERE Invoice_Reference_Number__c='DGDEMO26-INV-01'];
  new DG8Reminders().execute(null,new List<Invoice__c>{i});
  System.assertEquals(0,[SELECT count() FROM Follow_up_Log__c WHERE Follow_Up_Type__c='Automated Reminder']);
 }
 @IsTest static void batchLifecycle(){
  // No seeded invoices in this isolated test; exercises scheduler, start and finish.
  Test.startTest();
  new DG8Reminders().execute((SchedulableContext)null);
  Test.stopTest();
  System.assertEquals(0,[SELECT count() FROM Follow_up_Log__c]);
 }
}
