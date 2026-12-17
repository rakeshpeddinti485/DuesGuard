public without sharing class DG8Reminders implements Database.Batchable<SObject>, Schedulable {
 public class ReminderException extends Exception {}
 public Database.QueryLocator start(Database.BatchableContext bc){
  return Database.getQueryLocator([SELECT Id,Buyer__c,Invoice_Date__c,Payment_Due_Date__c,Outstanding_Amount__c,Days_Overdue__c,OwnerId FROM Invoice__c WHERE Invoice_Status__c='Issued' AND Outstanding_Amount__c>0 AND Payment_Due_Date__c!=null AND Buyer__r.DuesGuard_Buyer__c=true]);
 }
 @TestVisible private static Id testOwner;
 @TestVisible private static DG_Reminder_Policy__mdt testPolicy;
 public void execute(Database.BatchableContext bc,List<Invoice__c> scope){
  DG_Reminder_Policy__mdt p=DG_Reminder_Policy__mdt.getInstance('Default');
  if(Test.isRunningTest() && testPolicy!=null)p=testPolicy;
  if(p==null||!p.Enabled__c||p.First_Day__c==null||p.Second_Day__c==null||p.Third_Day__c==null||p.Overdue_Repeat_Days__c==null||p.Overdue_Repeat_Days__c<=0)return;
  Id ownerId=testOwner;
  if(ownerId==null){
   List<User> owners=[SELECT Id FROM User WHERE IsActive=true AND UserRole.DeveloperName='DG6_Collections' LIMIT 2];
   if(owners.size()!=1)throw new ReminderException('Expected exactly one active DuesGuard Collections user. Review ownership before scheduling.');
   ownerId=owners[0].Id;
  }
  Set<Id> ids=new Map<Id,Invoice__c>(scope).keySet();
  List<Invoice__c> locked=[SELECT Id,Buyer__c,Invoice_Date__c,Payment_Due_Date__c,Outstanding_Amount__c,Days_Overdue__c,OwnerId FROM Invoice__c WHERE Id IN :ids AND Invoice_Status__c='Issued' AND Outstanding_Amount__c>0 FOR UPDATE];
  Map<String,Follow_up_Log__c> proposed=new Map<String,Follow_up_Log__c>();
  Date today=Date.today();
  for(Invoice__c i:locked){
   if(i.Payment_Due_Date__c==null||i.Invoice_Date__c==null)continue;
   Date due=i.Payment_Due_Date__c;
   String milestone=null;String key=null;
   Integer late=due.daysBetween(today);
   if(late>0 && Math.mod(late,p.Overdue_Repeat_Days__c.intValue())==0){milestone='Overdue Reminder';key='OD-'+String.valueOf(today);}
   else if(today==due){milestone='Due Date';key='DUE-'+String.valueOf(due);}
   else if(today<due){
    List<Integer> offsets=new List<Integer>{p.First_Day__c.intValue(),p.Second_Day__c.intValue(),p.Third_Day__c.intValue()};
    List<String> names=new List<String>{'Day 30','Day 40','Day 45'};
    for(Integer j=0;j<offsets.size();j++)if(today==i.Invoice_Date__c.addDays(offsets[j])){milestone=names[j];key='PRE-'+String.valueOf(today);break;}
   }
   if(milestone==null)continue;
   String k='DG8-'+String.valueOf(i.Id)+'-'+key;
   proposed.put(k,new Follow_up_Log__c(Buyer__c=i.Buyer__c,Invoice__c=i.Id,OwnerId=ownerId,Follow_Up_Type__c='Automated Reminder',Follow_Up_Status__c='Scheduled',Communication_Channel__c='Phone Call',Scheduled_Date_and_Time__c=System.now().addMinutes(15),Reminder_Milestone__c=milestone,Reminder_Key__c=k,Days_Overdue_at_Follow_up__c=late>0?late:0,Follow_Up_Outcome__c='Awaiting Response',Follow_Up_Notes__c='Scheduled collection reminder; no email sent.'));
  }
  Set<String> keys=proposed.keySet();
  for(Follow_up_Log__c existing:[SELECT Reminder_Key__c FROM Follow_up_Log__c WHERE Reminder_Key__c IN :keys])proposed.remove(existing.Reminder_Key__c);
  if(!proposed.isEmpty())insert proposed.values();
 }
 public void finish(Database.BatchableContext bc){}
 public void execute(SchedulableContext sc){Database.executeBatch(new DG8Reminders(),100);}
}
