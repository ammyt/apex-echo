// Keep schema tokens private. Access decisions are always checked on the current user.
public inherited sharing class EchoDescribe {
    private static Map<String,Schema.SObjectType> types;
    private static Map<String,Map<String,Schema.SObjectField>> fieldsByType =
        new Map<String,Map<String,Schema.SObjectField>>();
    private static Map<String,String> projections=new Map<String,String>();
    private static Id ownerId;
    public static Schema.SObjectType resolve(String api) {
        if (types == null || ownerId != UserInfo.getUserId()) {
            ownerId = UserInfo.getUserId();
            types = Schema.getGlobalDescribe();
            fieldsByType.clear();
            projections.clear();
        }
        if (String.isBlank(api)) return null;
        Schema.SObjectType token = types.get(api);
        // Namespace-local Describe keys may omit the package prefix. Match only
        // a fully qualified canonical name. Never strip a prefix or guess a package.
        if (token == null && api.indexOf('__') != api.lastIndexOf('__')) {
            try {
                Schema.DescribeSObjectResult found = Schema.describeSObjects(new List<String>{api})[0];
                if (found.getName() == api) token = found.getSObjectType();
            } catch (Exception unknownObject) {
                return null;
            }
        }
        return token;
    }
    public static String defaultProjection(String api) {
        Schema.SObjectType kind=resolve(api);
        if (!projections.containsKey(api)) {
            Map<String,Schema.SObjectField> fields=kind.getDescribe().fields.getMap();
            fieldsByType.put(api,fields);
            projections.put(api,String.join(new List<String>(fields.keySet()),','));
        }
        return projections.get(api);
    }
    // Describe maps can use short keys inside a package. Only accept an exact
    // canonical match on fallback, including the caller's namespace.
    public static Schema.SObjectField resolveField(Map<String,Schema.SObjectField> fields,String name) {
        if (String.isBlank(name)) return null;
        Schema.SObjectField direct = fields.get(name);
        if (direct != null || name.indexOf('__') == name.lastIndexOf('__')) return direct;
        for (Schema.SObjectField candidate : fields.values()) {
            if (candidate.getDescribe().getName() == name) return candidate;
        }
        return null;
    }
    public static Schema.SObjectField fieldFor(String api,String name) {
        Schema.SObjectType kind = resolve(api);
        if (kind == null) return null;
        if (!fieldsByType.containsKey(api)) fieldsByType.put(api,kind.getDescribe().fields.getMap());
        return resolveField(fieldsByType.get(api),name);
    }
}
