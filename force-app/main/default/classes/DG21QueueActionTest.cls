@IsTest private class DG21QueueActionTest {
    @TestSetup static void seed(){DG7Seed.run();}
    private static DG21QueueAction.Input input(String op,String id){
        DG21QueueAction.Input i=new DG21QueueAction.Input();i.operation=op;i.targetId=id;return i;
    }
    @IsTest static void authorizedRequests(){
        DG20WorkController.testAllowed=true;
        payment__c p=[SELECT Id FROM payment__c WHERE Payment_Reference_Number__c='DGDEMO26-PAY-01'];
        Invoice__c inv=[SELECT Id FROM Invoice__c WHERE Invoice_Reference_Number__c='DGDEMO26-INV-04'];
        Test.startTest();
        String a=DG21QueueAction.submit(new List<DG21QueueAction.Input>{input('ALLOCATE',String.valueOf(p.Id))})[0].requestId;
        String r=DG21QueueAction.submit(new List<DG21QueueAction.Input>{input('OPEN_RECOVERY',String.valueOf(inv.Id))})[0].requestId;
        Test.stopTest();
        System.assertNotEquals(a,r);
        Set<Id> ids=new Set<Id>{(Id)a,(Id)r};
        System.assertEquals(2,[SELECT COUNT() FROM DG20_Work_Request__c WHERE Id IN :ids AND State__c='Pending' WITH SYSTEM_MODE]);
        System.assertEquals(0,[SELECT COUNT() FROM Payment_Allocation__c WHERE payment__c=:p.Id]);
    }
    @IsTest static void rejectInvalid(){
        DG20WorkController.testAllowed=false;
        payment__c p=[SELECT Id FROM payment__c WHERE Payment_Reference_Number__c='DGDEMO26-PAY-01'];
        String id=String.valueOf(p.Id);
        Integer denied=0;
        try{DG21QueueAction.submit(null);}catch(Exception e){denied++;}
        try{DG21QueueAction.submit(new List<DG21QueueAction.Input>{input('REVERSE',id)});}catch(Exception e){denied++;}
        try{DG21QueueAction.submit(new List<DG21QueueAction.Input>{input('OPEN_RECOVERY',id)});}catch(Exception e){denied++;}
        try{DG21QueueAction.submit(new List<DG21QueueAction.Input>{input('ALLOCATE','invalid')});}catch(Exception e){denied++;}
        try{DG21QueueAction.submit(new List<DG21QueueAction.Input>{input('ALLOCATE',id)});}catch(Exception e){denied++;}
        System.assertEquals(5,denied);
    }
}
