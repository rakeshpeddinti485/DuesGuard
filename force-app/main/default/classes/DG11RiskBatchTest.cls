@IsTest private class DG11RiskBatchTest {
    @IsTest static void demoAndHoldPreservation(){
        DG7Seed.run();
        Account a=[SELECT Id FROM Account WHERE Name='DGDEMO26 Buyer Alpha'];
        a.Credit_Hold__c=true;update a;
        Test.startTest();
        new DG11RiskBatch().execute((SchedulableContext)null);
        Test.stopTest();
        Map<String,Account> buyers=new Map<String,Account>();
        for(Account b:[SELECT Name,Buyer_Risk_Score__c,Risk_Category__c,Credit_Hold__c,Average_Payment_Delay__c,Last_Risk_Calculated__c FROM Account WHERE DuesGuard_Buyer__c=true])buyers.put(b.Name,b);
        System.assertEquals(50,buyers.get('DGDEMO26 Buyer Alpha').Buyer_Risk_Score__c);
        System.assertEquals('High',buyers.get('DGDEMO26 Buyer Beta').Risk_Category__c);
        System.assertEquals(true,buyers.get('DGDEMO26 Buyer Alpha').Credit_Hold__c);
        System.assertEquals(null,buyers.get('DGDEMO26 Buyer Beta').Average_Payment_Delay__c);
        System.assertNotEquals(null,buyers.get('DGDEMO26 Buyer Beta').Last_Risk_Calculated__c);
    }
    @IsTest static void allBuyersIncludesNoInvoices(){
        Account a=new Account(Name='DG11 Empty Buyer',GSTIN__c='37AAACD0001A1ZT',DuesGuard_Buyer__c=true,Buyer_Status__c='Active',Written_Payment_Agreement__c=true,Credit_Terms_Days__c=30,Collections_Email__c='empty@example.com');insert a;
        Test.startTest();Database.executeBatch(new DG11RiskBatch(true),20);Test.stopTest();
        a=[SELECT Buyer_Risk_Score__c,Risk_Category__c,Credit_Hold__c FROM Account WHERE Id=:a.Id];
        System.assertEquals(0,a.Buyer_Risk_Score__c);System.assertEquals('Low',a.Risk_Category__c);System.assertEquals(false,a.Credit_Hold__c);
    }
}
