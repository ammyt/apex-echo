// Keep schema tokens private. Access decisions are always checked on the current user.
public inherited sharing class SelectorDescribe {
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
        return types.get(api);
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
    public static Schema.SObjectField fieldFor(String api,String name) {
        Schema.SObjectType kind = resolve(api);
        if (kind == null) return null;
        if (!fieldsByType.containsKey(api)) fieldsByType.put(api,kind.getDescribe().fields.getMap());
        return fieldsByType.get(api).get(name);
    }
}
