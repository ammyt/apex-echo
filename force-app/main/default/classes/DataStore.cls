// The production path never dispatches actions. Each native trigger owns that step.
public inherited sharing class DataStore {
    @TestVisible private static IDataStore selected;
    private static final IDataStore NATIVE_STORE = new PlatformStore();
    public static IDataStore current() {
        return selected == null ? NATIVE_STORE : selected;
    }
    private class PlatformStore implements IDataStore {
        public void insertRecords(List<SObject> rows) {
            AutomationCache.clear();
            try { insert as user rows; }
            finally { AutomationCache.clear(); }
        }
        public void updateRecords(List<SObject> rows) {
            AutomationCache.clear();
            try { update as user rows; }
            finally { AutomationCache.clear(); }
        }
        public void deleteRecords(List<SObject> rows) {
            AutomationCache.clear();
            try { delete as user rows; }
            finally { AutomationCache.clear(); }
        }
        public SelectorSource source() { return null; }
    }
}
