public with sharing class EchoAdmin {
    private static void authorize() {
        if (!FeatureManagement.checkPermission('Manage_Echo_Registry')) {
            throw new AuraHandledException('Assign the Echo Registry Admin permission set.');
        }
    }
    @AuraEnabled
    public static List<EchoAction__mdt> listActions() {
        authorize();
        return EchoAction__mdt.getAll().values();
    }
    @AuraEnabled
    public static String registryHealth() {
        authorize();
        return JSON.serialize(EchoHealth.check());
    }
    @AuraEnabled
    public static String validateDraft(String payload) {
        authorize();
        try {
            EchoAction__mdt draft = (EchoAction__mdt)JSON.deserialize(payload,EchoAction__mdt.class);
            EchoEngine.validateAction(draft);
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
        List<EchoAction__mdt> drafts,List<EchoAction__mdt> originals) {
        if (drafts == null || drafts.isEmpty() || drafts.size()>50 || originals==null) {
            throw new EchoEngine.ConfigurationException('Submit 1 to 50 actions');
        }
        Map<String,EchoAction__mdt> previous = new Map<String,EchoAction__mdt>();
        for (EchoAction__mdt item : originals) previous.put(item.DeveloperName.toLowerCase(),item);
        Map<String,EchoAction__mdt> current = new Map<String,EchoAction__mdt>();
        for (EchoAction__mdt item : EchoAction__mdt.getAll().values()) current.put(item.DeveloperName.toLowerCase(),item);
        Set<String> seen = new Set<String>();
        List<Metadata.CustomMetadata> output = new List<Metadata.CustomMetadata>();
        for (EchoAction__mdt draft : drafts) {
            String name = draft.DeveloperName;
            if (String.isBlank(name) || !Pattern.matches('[a-zA-Z][a-zA-Z0-9_]{0,39}',name) ||
                name.contains('__') || name.endsWith('_') || !seen.add(name.toLowerCase()) ||
                String.isBlank(draft.MasterLabel) || draft.MasterLabel.length()>40) {
                throw new EchoEngine.ConfigurationException('Missing, duplicate or invalid name or label');
            }
            EchoEngine.validateAction(draft);
            if (draft.ExecutionOrder__c<0 || draft.ExecutionOrder__c>999999 ||
                draft.ExecutionOrder__c!=draft.ExecutionOrder__c.intValue()) {
                throw new EchoEngine.ConfigurationException('Order must be an integer from 0 to 999999');
            }
            EchoAction__mdt live = current.get(name.toLowerCase());
            EchoAction__mdt baseline = previous.get(name.toLowerCase());
            String stale = name+' changed. Reload the registry before deploying.';
            if ((live==null)!=(baseline==null) || (live!=null && (!same(live.MasterLabel,baseline.MasterLabel) ||
                !live.DeveloperName.equals(name)))) throw new EchoEngine.ConfigurationException(stale);
            Metadata.CustomMetadata rec = new Metadata.CustomMetadata();
            rec.fullName = 'EchoAction.' + name;
            rec.label = draft.MasterLabel;
            for (String field : FIELDS) {
                Object val = draft.get(field);
                if (val instanceof String && ((String)val).length()>255) throw new EchoEngine.ConfigurationException(field+' exceeds 255 characters');
                if (live!=null && !same(live.get(field),baseline.get(field))) throw new EchoEngine.ConfigurationException(stale);
                if (live!=null && same(val,live.get(field))) continue;
                if (live==null && val==null) continue;
                Metadata.CustomMetadataValue entry = new Metadata.CustomMetadataValue();
                entry.field = field;
                entry.value = val;
                rec.values.add(entry);
            }
            if (live==null || !rec.values.isEmpty() || !same(live.MasterLabel,rec.label)) output.add(rec);
        }
        if (output.isEmpty()) throw new EchoEngine.ConfigurationException('No changes to deploy');
        return output;
    }
    public class Completion implements Metadata.DeployCallback {
        public void handleResult(Metadata.DeployResult result,Metadata.DeployCallbackContext context) {
            System.debug(LoggingLevel.INFO,'Echo Registry deployment '+result.id+' '+result.status);
        }
    }
    @AuraEnabled
    public static Id deployRegistry(String payload,String baselineJson) {
        authorize();
        if (!FeatureManagement.checkPermission('Deploy_Echo_Registry')) {
            throw new AuraHandledException('Assign the Echo Registry Deployer permission set.');
        }
        try {
            List<Metadata.CustomMetadata> records = prepare(
                (List<EchoAction__mdt>)JSON.deserialize(payload,List<EchoAction__mdt>.class),
                (List<EchoAction__mdt>)JSON.deserialize(baselineJson,List<EchoAction__mdt>.class));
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
