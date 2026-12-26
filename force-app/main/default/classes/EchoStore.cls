// The production path never dispatches actions. Each native trigger owns that step.
public inherited sharing class EchoStore {
    @TestVisible private static IEchoStore selected;
    // Only the test memory provider can install a policy or its system adapter.
    public interface Policy {
        Boolean allows(String op,String api,String field);
        Boolean hasPermission(String api);
    }
    @TestVisible private static Policy simulation;
    @TestVisible private static IEchoStore simulationSystem;
    public static Boolean simulating() { return simulation != null && selected != null; }
    public static Boolean hasPermission(String api) {
        return simulating() ? simulation.hasPermission(api) : FeatureManagement.checkPermission(api);
    }
    public static Boolean readable(Schema.DescribeSObjectResult obj) {
        return simulating() ? simulation.allows('READ',obj.getName(),null) : obj.isAccessible();
    }
    public static Boolean readable(Schema.DescribeFieldResult field) {
        return simulating() ? simulation.allows('READ',field.getSObjectType().getDescribe().getName(),field.getName())
            : field.isAccessible();
    }
    public static Boolean writable(Schema.DescribeSObjectResult obj,String op) {
        return simulating() ? simulation.allows(op,obj.getName(),null)
            : (op=='INSERT' ? obj.isCreateable() : obj.isUpdateable());
    }
    public static Boolean writable(Schema.DescribeFieldResult field,String op) {
        return simulating() ? simulation.allows(op,field.getSObjectType().getDescribe().getName(),field.getName())
            : (op=='INSERT' ? field.isCreateable() : field.isUpdateable());
    }
    private static final IEchoStore NATIVE_STORE = new PlatformStore();
    public static IEchoStore current() {
        return selected == null ? NATIVE_STORE : selected;
    }
    private static final IEchoStore SYSTEM_STORE=new SystemStore();
    public static IEchoStore userMode() { return current(); }
    public static IEchoStore systemMode() { return selected==null ? SYSTEM_STORE : (simulating() ? simulationSystem : selected); }
    private inherited sharing class SystemStore implements IEchoStore {
        public void insertRecords(List<SObject> rows) {
            EchoCache.clear();
            try { insert as system rows; } finally { EchoCache.clear(); }
        }
        public void updateRecords(List<SObject> rows) {
            EchoCache.clear();
            try { update as system rows; } finally { EchoCache.clear(); }
        }
        public void deleteRecords(List<SObject> rows) {
            EchoCache.clear();
            try { delete as system rows; } finally { EchoCache.clear(); }
        }
        public EchoSelectorSource source() { return null; }
    }
    private inherited sharing class PlatformStore implements IEchoStore {
        public void insertRecords(List<SObject> rows) {
            EchoCache.clear();
            try { insert as user rows; }
            finally { EchoCache.clear(); }
        }
        public void updateRecords(List<SObject> rows) {
            EchoCache.clear();
            try { update as user rows; }
            finally { EchoCache.clear(); }
        }
        public void deleteRecords(List<SObject> rows) {
            EchoCache.clear();
            try { delete as user rows; }
            finally { EchoCache.clear(); }
        }
        public EchoSelectorSource source() { return null; }
    }
}
