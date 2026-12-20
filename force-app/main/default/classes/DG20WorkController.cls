// User-facing, additive facade. No direct financial DML in the caller transaction.
public with sharing class DG20WorkController {
    @TestVisible private static Boolean testAllowed;
    public static String permissionFor(String op) {
        if (new Set<String>{'ALLOCATE','REVERSE','INTEREST','ROLLUP'}.contains(op)) return 'DG20_Finance';
        if (new Set<String>{'OPEN_RECOVERY','REFRESH_RECOVERY'}.contains(op)) return 'DG20_Collections';
        if (op=='POST_WRITEOFF') return 'DG20_Writeoff';
        return null;
    }
    private static Boolean authorized(String op) {
        String p=permissionFor(op);
        if(p==null) return false;
        if(Test.isRunningTest() && testAllowed!=null) return testAllowed;
        return FeatureManagement.checkPermission(p);
    }
    @AuraEnabled(cacheable=true)
    public static List<String> allowedOperations(){
        List<String> result=new List<String>();
        for(String op:new List<String>{'ALLOCATE','REVERSE','INTEREST','ROLLUP','OPEN_RECOVERY','REFRESH_RECOVERY','POST_WRITEOFF'})
            if(authorized(op))result.add(op);
        return result;
    }
    private static Id visibleBuyer(String op,Id target){
        Id buyerId;
        if(op=='ALLOCATE'||op=='REVERSE'){
            if(target.getSObjectType()!=payment__c.SObjectType || !payment__c.SObjectType.getDescribe().isUpdateable())
                throw new AuraHandledException('Payment edit access is required.');
            payment__c p=[SELECT Buyer__c FROM payment__c WHERE Id=:target WITH USER_MODE];
            buyerId=p.Buyer__c;
        } else if(op=='ROLLUP'){
            if(target.getSObjectType()!=Account.SObjectType) throw new AuraHandledException('Select a buyer.');
            buyerId=target;
        } else if(op=='REFRESH_RECOVERY'){
            if(target.getSObjectType()!=Recovery_Case__c.SObjectType || !Recovery_Case__c.SObjectType.getDescribe().isUpdateable())
                throw new AuraHandledException('Recovery case edit access is required.');
            Recovery_Case__c r=[SELECT Buyer__c FROM Recovery_Case__c WHERE Id=:target WITH USER_MODE];
            buyerId=r.Buyer__c;
        } else {
            if(target.getSObjectType()!=Invoice__c.SObjectType) throw new AuraHandledException('Select an invoice.');
            if(op!='OPEN_RECOVERY' && !Invoice__c.SObjectType.getDescribe().isUpdateable()) throw new AuraHandledException('Invoice edit access is required.');
            Invoice__c i=[SELECT Buyer__c FROM Invoice__c WHERE Id=:target WITH USER_MODE];
            buyerId=i.Buyer__c;
        }
        Account a=[SELECT Id,DuesGuard_Buyer__c FROM Account WHERE Id=:buyerId WITH USER_MODE];
        if(!a.DuesGuard_Buyer__c) throw new AuraHandledException('Not a DuesGuard buyer.');
        return buyerId;
    }
    @AuraEnabled
    public static String enqueue(String operation,Id targetId,String reason,Decimal reviewedAmount){
        if(!authorized(operation)||targetId==null)throw new AuraHandledException('Operation is not authorized.');
        if(reason!=null && reason.length()>255)throw new AuraHandledException('Reason must be 255 characters or fewer.');
        if((operation=='REVERSE'||operation=='POST_WRITEOFF') && String.isBlank(reason))
            throw new AuraHandledException('Provide a review reason.');
        if(operation=='POST_WRITEOFF' && (reviewedAmount==null||reviewedAmount<=0))
            throw new AuraHandledException('Enter the independently verified approved principal.');
        try {
            Id buyerId=visibleBuyer(operation,targetId);
            DG20_Work_Request__c r=new DG20_Work_Request__c(
              OwnerId=UserInfo.getUserId(),Operation__c=operation,Target_Id__c=String.valueOf(targetId),
              Buyer_Id__c=String.valueOf(buyerId),State__c='Pending',Reason__c=reason,
              Reviewed_Amount__c=operation=='POST_WRITEOFF'?reviewedAmount:null,
              Active_Key__c=operation+'-'+String.valueOf(targetId));
            // Controlled insert: ordinary users have no create/edit permission on the audit queue.
            insert as system r;
            return String.valueOf(r.Id);
        } catch(Exception e) {
            if(e instanceof AuraHandledException)throw e;
            throw new AuraHandledException('Request not created. Verify record access, eligibility and whether an identical request is pending.');
        }
    }
    @AuraEnabled
    public static List<DG20_Work_Request__c> recent(){
        if(allowedOperations().isEmpty())throw new AuraHandledException('Operation access is required.');
        return [SELECT Id,Name,Target_Id__c,Operation__c,State__c,Outcome__c,Reason__c,Reviewed_Amount__c,Finished_At__c,CreatedDate
          FROM DG20_Work_Request__c WHERE OwnerId=:UserInfo.getUserId() WITH USER_MODE ORDER BY CreatedDate DESC LIMIT 50];
    }
}
