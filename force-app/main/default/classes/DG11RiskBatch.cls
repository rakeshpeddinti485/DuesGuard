// Administrative job. Do not grant Apex access to ordinary users.
public without sharing class DG11RiskBatch implements Database.Batchable<SObject>, Schedulable {
    private Boolean demoOnly;
    public class RiskException extends Exception {}
    public DG11RiskBatch(){ demoOnly=true; }
    public DG11RiskBatch(Boolean allBuyers){ demoOnly=(allBuyers!=true); }
    private static Decimal z(Decimal n){ return n==null?0:n; }
    private static DG_Risk_Policy__mdt policy(){
        if(Test.isRunningTest()) return new DG_Risk_Policy__mdt(Enabled__c=true,Overdue_Ratio_Percent__c=50,Overdue_Invoice_Count__c=3,Average_Delay_Days__c=15,Oldest_Overdue_Days__c=45,Points_Per_Flag__c=25,Medium_Min__c=25,High_Min__c=50,Critical_Min__c=75,Credit_Hold_Min__c=75);
        return DG_Risk_Policy__mdt.getInstance('Default');
    }
    public Database.QueryLocator start(Database.BatchableContext bc){
        if(demoOnly) return Database.getQueryLocator([SELECT Id FROM Account WHERE DuesGuard_Buyer__c=true AND ((Name='DGDEMO26 Buyer Alpha' AND GSTIN__c='37AAACD0001A1ZT') OR (Name='DGDEMO26 Buyer Beta' AND GSTIN__c='37AAACD0002A1ZS')) WITH SYSTEM_MODE]);
        return Database.getQueryLocator([SELECT Id FROM Account WHERE DuesGuard_Buyer__c=true WITH SYSTEM_MODE]);
    }
    private class Stats {
        Decimal outstanding=0; Decimal overdue=0; Decimal lateCount=0; Decimal oldest=0;
        Decimal delayTotal=0; Integer settledCount=0;
    }
    public void execute(Database.BatchableContext bc,List<Account> scope){
        DG_Risk_Policy__mdt p=policy();
        if(p==null||!p.Enabled__c||scope.isEmpty())return;
        if(p.Overdue_Ratio_Percent__c==null||p.Overdue_Invoice_Count__c==null||p.Average_Delay_Days__c==null||p.Oldest_Overdue_Days__c==null||p.Points_Per_Flag__c==null||p.Medium_Min__c==null||p.High_Min__c==null||p.Critical_Min__c==null||p.Credit_Hold_Min__c==null||p.Overdue_Ratio_Percent__c<=0||p.Overdue_Ratio_Percent__c>100||p.Overdue_Invoice_Count__c<=0||p.Average_Delay_Days__c<=0||p.Oldest_Overdue_Days__c<=0||p.Points_Per_Flag__c<=0||p.Points_Per_Flag__c>100||p.Medium_Min__c<=0||p.High_Min__c<p.Medium_Min__c||p.Critical_Min__c<p.High_Min__c||p.Critical_Min__c>100||p.Credit_Hold_Min__c<=0||p.Credit_Hold_Min__c>100)throw new RiskException('Invalid risk policy. No scores updated.');
        Set<Id> ids=new Map<Id,Account>(scope).keySet();
        List<Account> buyers=[SELECT Id,Credit_Hold__c FROM Account WHERE Id IN :ids AND DuesGuard_Buyer__c=true WITH SYSTEM_MODE FOR UPDATE];
        Map<Id,Stats> stats=new Map<Id,Stats>();
        for(Account a:buyers) stats.put(a.Id,new Stats());
        Set<Id> eligible=stats.keySet();
        List<Invoice__c> invoices=[SELECT Buyer__c,Outstanding_Amount__c,Days_Overdue__c,Payment_Due_Date__c,Principal_Settlement_Date__c,Principal_Written_Off__c FROM Invoice__c WHERE Buyer__c IN :eligible AND Invoice_Status__c='Issued' WITH SYSTEM_MODE LIMIT 20001];
        if(invoices.size()>20000)throw new RiskException('Scope exceeds 20,000 invoices. Retry with smaller scope.');
        for(Invoice__c i:invoices){
            Stats s=stats.get(i.Buyer__c); Decimal outstanding=z(i.Outstanding_Amount__c); Decimal late=z(i.Days_Overdue__c);
            if(outstanding>0){s.outstanding+=outstanding;if(late>0){s.overdue+=outstanding;s.lateCount++;s.oldest=Math.max(s.oldest,late);}}
            if(outstanding==0&&z(i.Principal_Written_Off__c)==0&&i.Payment_Due_Date__c!=null&&i.Principal_Settlement_Date__c!=null){s.settledCount++;s.delayTotal+=Math.max(0,i.Payment_Due_Date__c.daysBetween(i.Principal_Settlement_Date__c));}
        }
        List<Account> changes=new List<Account>();
        for(Account a:buyers){
            Stats s=stats.get(a.Id);
            Decimal average=s.settledCount==0?null:(s.delayTotal/s.settledCount).setScale(2);
            Decimal ratio=s.outstanding==0?0:(100*s.overdue/s.outstanding);
            Decimal score=0;
            if(ratio>=p.Overdue_Ratio_Percent__c)score+=p.Points_Per_Flag__c;
            if(s.lateCount>=p.Overdue_Invoice_Count__c)score+=p.Points_Per_Flag__c;
            if(average!=null&&average>=p.Average_Delay_Days__c)score+=p.Points_Per_Flag__c;
            if(s.oldest>=p.Oldest_Overdue_Days__c)score+=p.Points_Per_Flag__c;
            score=Math.min(100,score).setScale(0);
            String category=score>=p.Critical_Min__c?'Critical':score>=p.High_Min__c?'High':score>=p.Medium_Min__c?'Medium':'Low';
            // Never release a pre-existing hold automatically; it may be manually imposed.
            changes.add(new Account(Id=a.Id,Buyer_Risk_Score__c=score,Risk_Category__c=category,Credit_Hold__c=(a.Credit_Hold__c||score>=p.Credit_Hold_Min__c),Average_Payment_Delay__c=average,Last_Risk_Calculated__c=System.now()));
        }
        if(!changes.isEmpty()) update as system changes;
    }
    public void finish(Database.BatchableContext bc){}
    public void execute(SchedulableContext sc){Database.executeBatch(new DG11RiskBatch(!demoOnly),20);}
}
