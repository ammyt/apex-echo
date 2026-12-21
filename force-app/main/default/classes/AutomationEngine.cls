public inherited sharing class AutomationEngine {
    public class ConfigurationException extends Exception {}
    public enum ActionType { FLOW, APEX, VALIDATION }
    @TestVisible private static Map<String,List<AutomationAction__mdt>> routes;
    private static Map<String,Schema.SObjectType> schemaTypes;
    private static Set<String> checked = new Set<String>();
    private static Integer depth = 0;
    @TestVisible private static Set<String> disabledNames = new Set<String>();
    @TestVisible private static Set<String> disabledTypes = new Set<String>();
    @TestVisible private static Set<String> disabledPhases = new Set<String>();
    @TestVisible private static Set<String> onlyNames;
    @TestVisible private static List<String> trace = new List<String>();

    private class BySequence implements Comparator<AutomationAction__mdt> {
        public Integer compare(AutomationAction__mdt a, AutomationAction__mdt b) {
            if (a.ExecutionOrder__c == b.ExecutionOrder__c) {
                return a.DeveloperName.compareTo(b.DeveloperName);
            }
            return a.ExecutionOrder__c < b.ExecutionOrder__c ? -1 : 1;
        }
    }
    @TestVisible private static Boolean testRule(String api,String expression,SObject row) {
        return RegistryFormula.plan(api,'INSERT',expression).evaluateRows(new List<SObject>{row},null)[0];
    }
    public static void validateAction(AutomationAction__mdt a) {
        String msg = 'Invalid action ' + a.DeveloperName + ' / ';
        if (String.isBlank(a.ObjectName__c) || a.ExecutionOrder__c == null ||
            !new Set<String>{'INSERT','UPDATE','DELETE','UNDELETE'}.contains(a.Operation__c) ||
            !new Set<String>{'BEFORE','VALIDATION','AFTER'}.contains(a.Stage__c) ||
            !new Set<String>{'FLOW','APEX','VALIDATION'}.contains(a.ActionType__c) ||
            (a.Operation__c == 'UNDELETE' && a.Stage__c != 'AFTER') ||
            ((a.ActionType__c == 'VALIDATION') != (a.Stage__c == 'VALIDATION'))) {
            throw new ConfigurationException(msg + 'operation, phase or kind');
        }
        if (schemaTypes == null) schemaTypes = Schema.getGlobalDescribe();
        Schema.SObjectType token = schemaTypes.get(a.ObjectName__c);
        if (token == null || !token.getDescribe().getName().equals(a.ObjectName__c)) {
            throw new ConfigurationException(msg + 'object API name');
        }
        Map<String,Schema.SObjectField> fields = token.getDescribe().fields.getMap();
        if (!String.isBlank(a.EntryCondition__c)) RegistryFormula.plan(a.ObjectName__c,a.Operation__c,a.EntryCondition__c);
        if (a.ActionType__c == 'VALIDATION') {
            if (String.isBlank(a.ErrorMessage__c) || String.isBlank(a.Formula__c) ||
                (!String.isBlank(a.ErrorField__c) && !fields.containsKey(a.ErrorField__c))) {
                throw new ConfigurationException(msg + 'validation formula, error or field');
            }
            RegistryFormula.plan(a.ObjectName__c,a.Operation__c,a.Formula__c);
        } else if (a.ActionType__c == 'APEX') {
            if (String.isBlank(a.ApexClass__c) || Type.forName(a.ApexClass__c) == null) {
                throw new ConfigurationException(msg + 'Apex class');
            }
        } else {
            if (String.isBlank(a.FlowName__c)) throw new ConfigurationException(msg + 'Flow name');
        }
    }
    private static List<AutomationAction__mdt> actions(String api, String op, String phase) {
        if (routes == null) {
            Map<String,List<AutomationAction__mdt>> nextRoutes = new Map<String,List<AutomationAction__mdt>>();
            for (AutomationAction__mdt a : AutomationAction__mdt.getAll().values()) {
                if (!a.Active__c) continue;
                String key = a.ObjectName__c + ':' + a.Operation__c + ':' + a.Stage__c;
                if (!nextRoutes.containsKey(key)) nextRoutes.put(key,new List<AutomationAction__mdt>());
                nextRoutes.get(key).add(a);
            }
            for (List<AutomationAction__mdt> groupRows : nextRoutes.values()) groupRows.sort(new BySequence());
            routes = nextRoutes;
        }
        List<AutomationAction__mdt> result = routes.get(api + ':' + op + ':' + phase);
        return result == null ? new List<AutomationAction__mdt>() : result;
    }

    public static void fromTrigger() {
        if (!Trigger.isExecuting || DataStore.current().source() != null) {
            throw new ConfigurationException('Unexpected native trigger in memory or outside DML');
        }
        String op = Trigger.isInsert ? 'INSERT' : Trigger.isUpdate ? 'UPDATE' :
            Trigger.isDelete ? 'DELETE' : 'UNDELETE';
        List<SObject> rows = Trigger.isDelete ? Trigger.old : Trigger.new;
        AutomationCache.clear();
        try {
            dispatchTriggerRows(op,rows);
        } finally {
            AutomationCache.clear();
        }
    }
    private static void dispatchTriggerRows(String op,List<SObject> rows) {
        if (Trigger.isBefore) {
            dispatch(op,'BEFORE',rows,Trigger.oldMap);
            dispatch(op,'VALIDATION',rows,Trigger.oldMap);
        } else {
            dispatch(op,'AFTER',rows,Trigger.oldMap);
        }
    }

    @TestVisible private static void dispatch(String op, String phase, List<SObject> rows,
                                              Map<Id,SObject> prior) {
        if (rows.isEmpty() || disabledPhases.contains(phase)) return;
        if (depth >= 12) throw new ConfigurationException('Automation depth exceeded at ' + op);
        depth++;
        try {
            String api = rows[0].getSObjectType().getDescribe().getName();
            List<AutomationAction__mdt> enabledActions=new List<AutomationAction__mdt>();
            for (AutomationAction__mdt a : actions(api,op,phase)) {
                if (disabledNames.contains(a.DeveloperName) || disabledTypes.contains(a.ActionType__c) ||
                    (onlyNames != null && !onlyNames.contains(a.DeveloperName))) continue;
                if (String.isNotBlank(a.BypassPermission__c) &&
                    FeatureManagement.checkPermission(a.BypassPermission__c)) continue;
                enabledActions.add(a);
            }
            // Only validation is read-only. Merge guaranteed reads, leaving gated
            // rejection formulas lazy so skipped rows never fetch extra parents.
            List<SObject> prepared;
            if (phase=='VALIDATION' && enabledActions.size()>1 && AutomationCache.isEnabled()) {
                RegistryParents batch=new RegistryParents(rows[0].getSObjectType());
                for (AutomationAction__mdt actionRow : enabledActions) {
                    String expression=String.isBlank(actionRow.EntryCondition__c) ?
                        actionRow.Formula__c : actionRow.EntryCondition__c;
                    if (String.isNotBlank(expression)) RegistryFormula.plan(api,op,expression).collectParents(batch);
                }
                if (batch.edges()>0) prepared=batch.prepare(rows);
            }
            for (AutomationAction__mdt a : enabledActions) {
                if (!checked.contains(a.DeveloperName)) {
                    validateAction(a);
                    checked.add(a.DeveloperName);
                }
                List<SObject> selected = new List<SObject>();
                List<Boolean> eligible;
                if (String.isNotBlank(a.EntryCondition__c)) {
                    RegistryFormula entryPlan=RegistryFormula.plan(api,op,a.EntryCondition__c);
                    eligible=prepared==null ? entryPlan.evaluateRows(rows,prior) : entryPlan.evaluatePrepared(prepared,prior);
                }
                for (Integer idx=0;idx<rows.size();idx++) {
                    SObject row = rows[idx];
                    if (row.hasErrors() && phase != 'VALIDATION') continue;
                    if (eligible == null || eligible[idx]) {
                        selected.add(row);
                    }
                }
                if (selected.isEmpty()) continue;
                if (Test.isRunningTest()) trace.add(a.DeveloperName);
                AutomationContext ctx = new AutomationContext(op,phase,selected,prior);
                if (a.ActionType__c == 'APEX') {
                    IAutomationAction action = (IAutomationAction)Type.forName(a.ApexClass__c).newInstance();
                    action.execute(ctx);
                } else if (a.ActionType__c == 'FLOW') {
                    AutomationFlow.run(a,ctx);
                } else {
                    RegistryFormula rulePlan=RegistryFormula.plan(api,op,a.Formula__c);
                    List<Boolean> rejected=prepared!=null && eligible==null ?
                        rulePlan.evaluatePrepared(prepared,prior) : rulePlan.evaluateRows(selected,prior);
                    for (Integer idx=0;idx<selected.size();idx++) {
                        SObject row = selected[idx];
                        if (!rejected[idx]) continue;
                        if (String.isBlank(a.ErrorField__c)) row.addError(a.ErrorMessage__c);
                        else row.addError(a.ErrorField__c,a.ErrorMessage__c);
                    }
                }
            }
        } finally {
            depth--;
        }
    }
}
