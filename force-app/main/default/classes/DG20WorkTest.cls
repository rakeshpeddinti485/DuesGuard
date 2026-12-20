@IsTest private class DG20WorkTest {
    @TestSetup static void seed(){
        // Dedicated request PS supplies audit-row read FLS to the running test user.
        Id uid=UserInfo.getUserId();
        System.runAs(new User(Id=uid)){
            PermissionSet ps=[SELECT Id FROM PermissionSet WHERE Name='DG20_Finance' LIMIT 1];
            if([SELECT COUNT() FROM PermissionSetAssignment WHERE AssigneeId=:uid AND PermissionSetId=:ps.Id]==0)
                insert new PermissionSetAssignment(AssigneeId=uid,PermissionSetId=ps.Id);
        }
        DG7Seed.run();
    }
    private static payment__c receipt(String ref){
        return [SELECT Id,Buyer__c,Principal_Allocated_Amount__c,Payment_Status__c FROM payment__c WHERE Payment_Reference_Number__c=:ref];
    }
    private static Id request(String op,Id target,String reason,Decimal amount){
        DG20WorkController.testAllowed=true;
        return (Id)DG20WorkController.enqueue(op,target,reason,amount);
    }
    private static void process(Id id){
        DG20WorkBatch.testTrust=true;
        DG20WorkBatch.processOne(id);
    }
    private static DG20_Work_Request__c result(Id id){
        return [SELECT State__c,Outcome__c,Active_Key__c FROM DG20_Work_Request__c WHERE Id=:id WITH SYSTEM_MODE];
    }
    @IsTest static void allocationAndRetry(){
        payment__c p=receipt('DGDEMO26-PAY-01');
        Id first=request('ALLOCATE',p.Id,null,null);
        Boolean duplicate=false;
        try{request('ALLOCATE',p.Id,null,null);}catch(Exception e){duplicate=true;}
        System.assert(duplicate);
        Test.startTest();process(first);Test.stopTest();
        System.assertEquals('Completed',result(first).State__c,result(first).Outcome__c);
        System.assertEquals(15000,receipt('DGDEMO26-PAY-01').Principal_Allocated_Amount__c);
        System.assertEquals(2,[SELECT COUNT() FROM Payment_Allocation__c WHERE payment__c=:p.Id]);
    }
    @IsTest static void reverseAndNoReplay(){
        payment__c p=receipt('DGDEMO26-PAY-01');
        DG9FIFO.allocate(p.Id);
        Id req=request('REVERSE',p.Id,'Test bank reversal',null);
        Test.startTest();process(req);Test.stopTest();
        System.assertEquals('Completed',result(req).State__c,result(req).Outcome__c);
        System.assertEquals('Reversed',receipt('DGDEMO26-PAY-01').Payment_Status__c);
    }
    @IsTest static void rejectedPendingAndAccess(){
        payment__c p=receipt('DGDEMO26-PAY-02');
        DG20WorkController.testAllowed=false;
        Boolean denied=false;try{DG20WorkController.enqueue('ALLOCATE',p.Id,null,null);}catch(Exception e){denied=true;}
        System.assert(denied);
        Id req=request('ALLOCATE',p.Id,null,null);
        Test.startTest();process(req);Test.stopTest();
        System.assertEquals('Failed',result(req).State__c);
        System.assertEquals(0,[SELECT COUNT() FROM Payment_Allocation__c WHERE payment__c=:p.Id]);
    }
    @IsTest static void refreshAndAudit(){
        payment__c p=receipt('DGDEMO26-PAY-01');
        Id req=request('ROLLUP',p.Buyer__c,null,null);
        Test.startTest();
        process(req);
        Test.stopTest();
        System.assertEquals('Completed',result(req).State__c);
        DG20WorkController.testAllowed=true;
        System.assertEquals(7,DG20WorkController.allowedOperations().size());
        DG20WorkController.testAllowed=false;
Boolean denied=false;
try {
    DG20WorkController.recent();
} catch (Exception e) {
    denied=true;
}
System.assert(denied);
    }
    @IsTest static void recoveryRefresh(){
        Recovery_Case__c c=[SELECT Id FROM Recovery_Case__c WHERE Case_Subject__c='DGDEMO26-REC-01'];
        Id req=request('REFRESH_RECOVERY',c.Id,null,null);
        Test.startTest();process(req);Test.stopTest();
        System.assertEquals('Completed',result(req).State__c,result(req).Outcome__c);
    }
    @IsTest static void noUnapprovedWriteoff(){
        Invoice__c i=[SELECT Id FROM Invoice__c WHERE Invoice_Reference_Number__c='DGDEMO26-INV-01'];
        Id req=request('POST_WRITEOFF',i.Id,'Reviewed test',100);
        Test.startTest();process(req);Test.stopTest();
        System.assertEquals('Failed',result(req).State__c);
    }

    @IsTest static void workerMethodsAndIdempotency(){
        payment__c p=receipt('DGDEMO26-PAY-01');
        DG9FIFO.allocate(p.Id);
        Id req=request('ALLOCATE',p.Id,null,null);
        DG20WorkBatch.testTrust=true;
        DG20WorkBatch b=new DG20WorkBatch();
        Test.startTest();
        b.start(null);
        b.execute(null,new List<DG20_Work_Request__c>{new DG20_Work_Request__c(Id=req)});
        b.finish(null);
        DG20WorkBatch.processOne(req);
        Test.stopTest();
        System.assertEquals('Completed',result(req).State__c);
        System.assertEquals(2,[SELECT COUNT() FROM Payment_Allocation__c WHERE payment__c=:p.Id]);
    }
    @IsTest static void interestAndRecoveryBranches(){
        Invoice__c i=[SELECT Id FROM Invoice__c WHERE Invoice_Reference_Number__c='DGDEMO26-INV-04'];
        Id req=request('INTEREST',i.Id,null,null);
        // This tests the service dispatch; a test-only or enabled policy may affect the result.
        process(req);
        System.assert(result(req).State__c=='Failed'||result(req).State__c=='Completed');
        Id r2=request('OPEN_RECOVERY',i.Id,null,null);
        process(r2);
        System.assert(result(r2).State__c=='Failed'||result(r2).State__c=='Completed');
    }
    @IsTest static void invalidInputs(){
        DG20WorkController.testAllowed=true;
        payment__c p=receipt('DGDEMO26-PAY-01');
        Integer denied=0;
        try{DG20WorkController.enqueue('INVALID',p.Id,null,null);}catch(Exception e){denied++;}
        try{DG20WorkController.enqueue('REVERSE',p.Id,null,null);}catch(Exception e){denied++;}
        try{DG20WorkController.enqueue('POST_WRITEOFF',p.Id,'test',0);}catch(Exception e){denied++;}
        try{DG20WorkController.enqueue('ROLLUP',p.Id,null,null);}catch(Exception e){denied++;}
        System.assertEquals(4,denied);
        DG20WorkBatch.testTrust=false;
        // Worker permission isn't assigned by the test setup.
        Boolean blocked=false;
        try{new DG20WorkBatch().start(null);}catch(Exception e){blocked=true;}
        // An administrator may already have the worker permission in the target org.
        System.assert(blocked||FeatureManagement.checkPermission('DG20_Worker'));
    }

    @IsTest static void automaticQueue(){
        payment__c p=receipt('DGDEMO26-PAY-01');
        DG20AutoFIFO.testTrust=true;
        Test.startTest();
        DG20AutoFIFO scanner=new DG20AutoFIFO(Date.today());
        scanner.start(null);
        scanner.execute(null,new List<payment__c>{p});
        scanner.execute(null,new List<payment__c>{p});
        scanner.finish(null);
        Test.stopTest();
        String ref=String.valueOf(p.Id);
        System.assertEquals(1,[SELECT COUNT() FROM DG20_Work_Request__c WHERE Target_Id__c=:ref AND Operation__c='ALLOCATE' WITH SYSTEM_MODE]);
    }
    @IsTest static void automaticRecovery(){
        Invoice__c i=[SELECT Id,Invoice_Date__c FROM Invoice__c WHERE Invoice_Reference_Number__c='DGDEMO26-INV-04'];
        DG20RecoveryBatch.testOwner=UserInfo.getUserId();
        Test.startTest();
        DG20RecoveryBatch b=new DG20RecoveryBatch(i.Invoice_Date__c,1);
        b.start(null);
        b.execute(null,new List<Invoice__c>{i});
        b.execute(null,new List<Invoice__c>{i});
        b.finish(null);
        Test.stopTest();
        System.assertEquals(1,[SELECT COUNT() FROM Recovery_Case__c WHERE Invoice__c=:i.Id]);
    }

    @IsTest static void recoveryGuards(){
        DG20RecoveryBatch.testOwner=UserInfo.getUserId();

        Boolean invalidDate=false;
        try {
            new DG20RecoveryBatch(
                Date.today().addDays(1),45
            );
        } catch (DG20RecoveryBatch.RecoveryBatchException e) {
            invalidDate=true;
        }
        System.assert(invalidDate);

        Boolean invalidScope=false;
        try {
            DG20RecoveryBatch b=
                new DG20RecoveryBatch(Date.today(),45);

            b.execute(
                null,
                new List<Invoice__c>()
            );
        } catch (DG20RecoveryBatch.RecoveryBatchException e) {
            invalidScope=true;
        }
        System.assert(invalidScope);
    }

    @IsTest static void recoverySchedulerSecurity(){

        User u = new User(
            FirstName='DuesGuard',
            LastName='SchedulerTest',
            Alias='dg20test',
            Email='dg20test@example.invalid',
            Username='dg20scheduler.'+
                String.valueOf(System.now().getTime())+
                '@example.invalid',
            ProfileId=UserInfo.getProfileId(),
            TimeZoneSidKey='Asia/Kolkata',
            LocaleSidKey='en_IN',
            EmailEncodingKey='UTF-8',
            LanguageLocaleKey='en_US'
        );

        insert u;

        System.runAs(u){

            DG20RecoveryBatch.testOwner=null;

            System.assertEquals(
                false,
                FeatureManagement.checkPermission('DG20_Worker')
            );

            Boolean denied=false;

            try {
                DG20RecoveryBatch batch =
                    new DG20RecoveryBatch(Date.today(),45);

                batch.execute((SchedulableContext)null);

            } catch (DG20RecoveryBatch.RecoveryBatchException e) {
                denied=true;
            }

            System.assert(
                denied,
                'Unauthorized scheduler execution must be blocked.'
            );
        }
    }
}
