// The input record collection supplies IDs and the concrete Flow object type.
public with sharing class AutomationRead {
    public class Request {
        public List<SObject> records;
        public String fields;
    }
    public class Response {
        public List<SObject> records;
    }
    public static List<Response> readRows(List<Request> requests) {
        List<Response> output = new List<Response>();
        if (requests.isEmpty()) return output;
        String projection = requests[0].fields;
        Schema.SObjectType kind;
        Set<Id> keys = new Set<Id>();
        for (Request req : requests) {
            if (req.fields != projection || req.records == null || String.isBlank(projection)) {
                throw new AutomationEngine.ConfigurationException('Supply one field list and records');
            }
            for (SObject item : req.records) {
                if (kind == null) kind = item.getSObjectType();
                if (item.Id == null || kind != item.getSObjectType()) {
                    throw new AutomationEngine.ConfigurationException('Expected IDs for one object');
                }
                keys.add(item.Id);
            }
        }
        Map<Id,SObject> matches = new Map<Id,SObject>();
        if (kind != null) {
            Map<String,Schema.SObjectField> fields = kind.getDescribe().fields.getMap();
            List<String> names = new List<String>{'Id'};
            for (String token : projection.split(',')) {
                String f = token.trim();
                if (!fields.containsKey(f)) throw new AutomationEngine.ConfigurationException('Unknown field ' + f);
                if (f != 'Id') names.add(fields.get(f).getDescribe().getName());
            }
            List<SObject> found = (List<SObject>)Selector.of(kind.getDescribe().getName())
                .over(String.join(names,',')).filter('Id IN :keys')
                .bindParams(new Map<String,Object>{'keys'=>keys}).executeQuery();
            matches = new Map<Id,SObject>(found);
        }
        for (Request req : requests) {
            Response result = new Response();
            result.records = new List<SObject>();
            for (SObject item : req.records) if (matches.containsKey(item.Id)) result.records.add(matches.get(item.Id));
            output.add(result);
        }
        return output;
    }
}
