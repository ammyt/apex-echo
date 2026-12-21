public with sharing class AutomationAdmin {
    private static void authorize() {
        if (!FeatureManagement.checkPermission('Manage_Automation_Registry')) {
            throw new AuraHandledException('Assign the Automation Registry Admin permission set.');
        }
    }
    @AuraEnabled
    public static List<AutomationAction__mdt> listActions() {
        authorize();
        return AutomationAction__mdt.getAll().values();
    }
    @AuraEnabled
    public static String validateDraft(String payload) {
        authorize();
        try {
            AutomationAction__mdt draft = (AutomationAction__mdt)JSON.deserialize(payload,AutomationAction__mdt.class);
            AutomationEngine.validateAction(draft);
            return 'Registry fields and formula compilation passed. Verify the Flow contract or Apex interface and run tests before deployment.';
        } catch (Exception ex) {
            AuraHandledException problem = new AuraHandledException(ex.getMessage());
            problem.setMessage(ex.getMessage());
            throw problem;
        }
    }
    private static final List<String> FIELDS = ('ObjectName__c Operation__c Stage__c ActionType__c ExecutionOrder__c Active__c ' +
        'FlowName__c IncludePrior__c ApexClass__c Formula__c ErrorField__c ErrorMessage__c ' +
        'EntryCondition__c BypassPermission__c').split(' ');

    private static Boolean same(Object a,Object b) {
        if (a == null || b == null) return a == b;
        if (a instanceof String) return ((String)a).equals((String)b);
        return a == b;
    }
    @TestVisible private static List<Metadata.CustomMetadata> prepare(
        List<AutomationAction__mdt> drafts,List<AutomationAction__mdt> originals) {
        if (drafts == null || drafts.isEmpty() || drafts.size()>50 || originals==null) {
            throw new AutomationEngine.ConfigurationException('Submit 1 to 50 actions');
        }
        Map<String,AutomationAction__mdt> previous = new Map<String,AutomationAction__mdt>();
        for (AutomationAction__mdt item : originals) previous.put(item.DeveloperName.toLowerCase(),item);
        Map<String,AutomationAction__mdt> current = new Map<String,AutomationAction__mdt>();
        for (AutomationAction__mdt item : AutomationAction__mdt.getAll().values()) current.put(item.DeveloperName.toLowerCase(),item);
        Set<String> seen = new Set<String>();
        List<Metadata.CustomMetadata> output = new List<Metadata.CustomMetadata>();
        for (AutomationAction__mdt draft : drafts) {
            String name = draft.DeveloperName;
            if (String.isBlank(name) || !Pattern.matches('[a-zA-Z][a-zA-Z0-9_]{0,39}',name) ||
                name.contains('__') || name.endsWith('_') || !seen.add(name.toLowerCase()) ||
                String.isBlank(draft.MasterLabel) || draft.MasterLabel.length()>40) {
                throw new AutomationEngine.ConfigurationException('Missing, duplicate or invalid name or label');
            }
            AutomationEngine.validateAction(draft);
            if (draft.ExecutionOrder__c<0 || draft.ExecutionOrder__c>999999 ||
                draft.ExecutionOrder__c!=draft.ExecutionOrder__c.intValue()) {
                throw new AutomationEngine.ConfigurationException('Order must be an integer from 0 to 999999');
            }
            AutomationAction__mdt live = current.get(name.toLowerCase());
            AutomationAction__mdt baseline = previous.get(name.toLowerCase());
            String stale = name+' changed. Reload the registry before deploying.';
            if ((live==null)!=(baseline==null) || (live!=null && (!same(live.MasterLabel,baseline.MasterLabel) ||
                !live.DeveloperName.equals(name)))) throw new AutomationEngine.ConfigurationException(stale);
            Metadata.CustomMetadata rec = new Metadata.CustomMetadata();
            rec.fullName = 'AutomationAction.' + name;
            rec.label = draft.MasterLabel;
            for (String field : FIELDS) {
                Object val = draft.get(field);
                if (val instanceof String && ((String)val).length()>255) throw new AutomationEngine.ConfigurationException(field+' exceeds 255 characters');
                if (live!=null && !same(live.get(field),baseline.get(field))) throw new AutomationEngine.ConfigurationException(stale);
                if (live!=null && same(val,live.get(field))) continue;
                if (live==null && val==null) continue;
                Metadata.CustomMetadataValue entry = new Metadata.CustomMetadataValue();
                entry.field = field;
                entry.value = val;
                rec.values.add(entry);
            }
            if (live==null || !rec.values.isEmpty() || !same(live.MasterLabel,rec.label)) output.add(rec);
        }
        if (output.isEmpty()) throw new AutomationEngine.ConfigurationException('No changes to deploy');
        return output;
    }
    public class Completion implements Metadata.DeployCallback {
        public void handleResult(Metadata.DeployResult result,Metadata.DeployCallbackContext context) {
            System.debug(LoggingLevel.INFO,'Automation Registry deployment '+result.id+' '+result.status);
        }
    }
    @AuraEnabled
    public static Id deployRegistry(String payload,String baselineJson) {
        authorize();
        if (!FeatureManagement.checkPermission('Deploy_Automation_Registry')) {
            throw new AuraHandledException('Assign the Automation Registry Deployer permission set.');
        }
        try {
            List<Metadata.CustomMetadata> records = prepare(
                (List<AutomationAction__mdt>)JSON.deserialize(payload,List<AutomationAction__mdt>.class),
                (List<AutomationAction__mdt>)JSON.deserialize(baselineJson,List<AutomationAction__mdt>.class));
            Metadata.DeployContainer container = new Metadata.DeployContainer();
            for (Metadata.CustomMetadata rec : records) container.addMetadata(rec);
            return Metadata.Operations.enqueueDeployment(container,new Completion());
        } catch (Exception ex) {
            AuraHandledException problem = new AuraHandledException(ex.getMessage());
            problem.setMessage(ex.getMessage());
            throw problem;
        }
    }
}
