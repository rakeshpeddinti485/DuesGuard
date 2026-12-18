@IsTest private class DG13RecoveryTest {
    @IsTest static void openReuseAndSummary(){
        DG7Seed.run();Id i=[SELECT Id FROM Invoice__c WHERE Invoice_Reference_Number__c='DGDEMO26-INV-04'].Id;
        Test.startTest();Id r=DG13Recovery.openForInvoice(i,UserInfo.getUserId());System.assertEquals(r,DG13Recovery.openForInvoice(i,UserInfo.getUserId()));DG13Recovery.refreshSummary(r);Test.stopTest();
        Recovery_Case__c row=[SELECT Recovery_Case_Summary__c,Last_Summary_Generated__c,Principal_At_Opening__c,Case_Status__c FROM Recovery_Case__c WHERE Id=:r];
        System.assertEquals(18000,row.Principal_At_Opening__c);System.assertEquals('Open',row.Case_Status__c);System.assert(row.Recovery_Case_Summary__c.contains('DGDEMO26-INV-04'));System.assertNotEquals(null,row.Last_Summary_Generated__c);
    }
    @IsTest static void rejectPaidInvoice(){
        DG7Seed.run();
        Id paymentId=[SELECT Id FROM payment__c WHERE Payment_Reference_Number__c='DGDEMO26-PAY-01'].Id;
        DG9FIFO.allocate(paymentId);
        Id invoiceId=[SELECT Id FROM Invoice__c WHERE Invoice_Reference_Number__c='DGDEMO26-INV-01'].Id;
        Boolean rejected=false;try{DG13Recovery.openForInvoice(invoiceId,UserInfo.getUserId());}catch(DG13Recovery.RecoveryException e){rejected=true;}System.assert(rejected);
    }
}
