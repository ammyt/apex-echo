// Configuration inspection only. Never instantiate handlers or start interviews.
public with sharing class EchoHealth {
    public class Report {
        public Integer checked = 0;
        public List<String> errors = new List<String>();
        public List<String> warnings = new List<String>();
        public List<Finding> findings = new List<Finding>();
    }
    public class Finding {
        public String name, route, status, message;
        public Boolean active;
    }

    public static Report check() {
        return inspect(EchoAction__mdt.getAll().values());
    }

    private static String slot(EchoAction__mdt a) {
        return a.ObjectName__c + ' / ' + a.Operation__c + ' / ' + a.Stage__c + ' / ' +
            String.valueOf(a.ExecutionOrder__c == null ? null : a.ExecutionOrder__c.intValue());
    }

    @TestVisible private static Report inspect(List<EchoAction__mdt> actions) {
        Report result = new Report();
        Map<String,List<String>> slots = new Map<String,List<String>>();
        for (EchoAction__mdt a : actions) {
            if (a.Active__c != true || a.ExecutionOrder__c == null) continue;
            String key = slot(a);
            if (!slots.containsKey(key)) slots.put(key,new List<String>());
            slots.get(key).add(a.DeveloperName);
        }
        for (List<String> names : slots.values()) names.sort();
        for (EchoAction__mdt a : actions) {
            Finding item = new Finding();
            item.active = a.Active__c == true;
            item.name = a.DeveloperName;
            item.route = slot(a);
            item.status = item.active ? 'Passed' : 'Inactive';
            List<String> notes = new List<String>();
            String prefix = item.name + ' [' + item.route + '] ';
            List<String> peers = slots.get(item.route);
            if (item.active && peers != null && peers.size() > 1) {
                String note = 'Shared execution order. Name order is ' + String.join(peers, ', ') + '.';
                result.warnings.add(prefix + note);
                notes.add(note);
                item.status = 'Warning';
            }
            try {
                EchoEngine.validateAction(a);
                if (a.ExecutionOrder__c < 0 || a.ExecutionOrder__c > 999999 ||
                    a.ExecutionOrder__c != a.ExecutionOrder__c.intValue())
                    throw new EchoEngine.ConfigurationException('Order must be an integer from 0 to 999999.');
                if (a.ActionType__c == 'FLOW') {
                    if (!Pattern.matches('[a-zA-Z][a-zA-Z0-9_]*',a.FlowName__c))
                        throw new EchoEngine.ConfigurationException('Invalid Flow API name.');
                    notes.add('Verify active autolaunched Flow ' + a.FlowName__c + ' and its collection inputs in Flow Builder.');
                    if (item.status == 'Passed') item.status = 'Review';
                } else if (a.ActionType__c == 'APEX') {
                    notes.add('Class resolved. Verify IEchoAction and constructor in a test.');
                } else notes.add('Formula compiled.');
            } catch (Exception ex) {
                notes.add(ex.getMessage());
                if (item.active) {
                    result.errors.add(prefix + ex.getMessage());
                    item.status = 'Error';
                } else {
                    result.warnings.add(prefix + 'Inactive. ' + ex.getMessage());
                    item.status = 'Warning';
                }
            }
            item.message = String.join(notes,' ');
            result.findings.add(item);
            result.checked++;
        }
        return result;
    }
}
