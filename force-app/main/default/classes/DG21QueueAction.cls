// Used by dedicated screen flows. Does not create financial allocation rows directly.
public with sharing class DG21QueueAction {
    public class FlowRequestException extends Exception {}
    public class Input {
        @InvocableVariable(required=true label='Operation') public String operation;
        @InvocableVariable(required=true label='Target record ID') public String targetId;
    }
    public class Output {
        @InvocableVariable(label='Work request ID') public String requestId;
    }
    @InvocableMethod(label='Queue DuesGuard guided operation' description='Screen-flow only. Submit one authorized request to the DuesGuard 2.0 worker.')
    public static List<Output> submit(List<Input> inputs){
        if(inputs==null||inputs.size()!=1||inputs[0]==null)throw new FlowRequestException('This screen action accepts exactly one request.');
        Input req=inputs[0];
        if(req.operation!='ALLOCATE'&&req.operation!='OPEN_RECOVERY')throw new FlowRequestException('Unsupported guided operation.');
        Id target;
        try{target=(Id)req.targetId;}catch(Exception e){throw new FlowRequestException('Select a valid Salesforce record.');}
        if(target==null)throw new FlowRequestException('Select a record.');
        if(req.operation=='ALLOCATE'&&target.getSObjectType()!=payment__c.SObjectType)throw new FlowRequestException('Select a payment.');
        if(req.operation=='OPEN_RECOVERY'&&target.getSObjectType()!=Invoice__c.SObjectType)throw new FlowRequestException('Select an invoice.');
        // The existing facade checks custom permissions, object/record access, DuesGuard buyer and duplicate request key.
        Output result=new Output();
        result.requestId=DG20WorkController.enqueue(req.operation,target,null,null);
        return new List<Output>{result};
    }
}
