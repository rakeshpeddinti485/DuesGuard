// Read-only controller. Explicit user mode enforces CRUD, FLS and record sharing.
public with sharing class DG12DashboardController {
    @AuraEnabled(cacheable=true)
    public static Map<String,Object> loadDashboard(){
        Map<String,Object> result=new Map<String,Object>();
        List<AggregateResult> totals=[SELECT COUNT(Id) invoiceCount,SUM(Outstanding_Amount__c) principal,SUM(Interest_Recoverable__c) interest FROM Invoice__c WHERE Invoice_Status__c='Issued' WITH USER_MODE];
        result.put('invoiceCount',totals[0].get('invoiceCount'));
        result.put('principal',totals[0].get('principal')==null?0:totals[0].get('principal'));
        result.put('interest',totals[0].get('interest')==null?0:totals[0].get('interest'));
        List<AggregateResult> late=[SELECT COUNT(Id) overdueCount,SUM(Outstanding_Amount__c) overdue FROM Invoice__c WHERE Invoice_Status__c='Issued' AND Days_Overdue__c>0 AND Outstanding_Amount__c>0 WITH USER_MODE];
        result.put('overdueCount',late[0].get('overdueCount'));
        result.put('overdue',late[0].get('overdue')==null?0:late[0].get('overdue'));
        List<Account> buyers=[SELECT Id,Name,Buyer_Risk_Score__c,Risk_Category__c,Credit_Hold__c,Last_Risk_Calculated__c FROM Account WHERE DuesGuard_Buyer__c=true WITH USER_MODE ORDER BY Buyer_Risk_Score__c DESC NULLS LAST,Name LIMIT 25];
        result.put('buyers',buyers);return result;
    }
}
