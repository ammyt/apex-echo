public inherited sharing class AutomationBeforeSave {
    public class Request {
        @InvocableVariable(required=true label='Changed triggering records')
        public List<SObject> records;
        @InvocableVariable(required=true label='Fields to change')
        public String fields;
    }
    @InvocableMethod(label='Automation - Update Triggering Records' category='Automation'
        description='Before save only. Apply selected fields from the complete ordered collection without another save.'
        configurationEditor='c-automation-before-editor')
    public static void run(List<Request> requests) {
        if (requests.size()!=1) throw new AutomationEngine.ConfigurationException('Expected one registered batch');
        AutomationFlow.applyChanges(requests[0].records,requests[0].fields);
    }
}
