public inherited sharing class EchoBeforeSave {
    public class Request {
        @InvocableVariable(required=true label='Changed triggering records')
        public List<SObject> records;
        @InvocableVariable(required=true label='Fields to change')
        public String fields;
        @InvocableVariable(label='Execution Context' description='Defaults to User Mode. Elevated modes require the matching Echo permission.')
        public String executionMode;
    }
    @InvocableMethod(label='Echo - Update Triggering Records' category='Echo'
        description='Before save only. Apply selected fields from the complete ordered collection without another save.'
        configurationEditor='c-echo-before-editor')
    public static void run(List<Request> requests) {
        if (requests.size()!=1) throw new EchoEngine.ConfigurationException('Expected one registered batch');
        EchoFlow.applyRequest(requests[0]);
    }
}
