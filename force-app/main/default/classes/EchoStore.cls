// The production path never dispatches actions. Each native trigger owns that step.
public inherited sharing class EchoStore {
    @TestVisible private static IEchoStore selected;
    private static final IEchoStore NATIVE_STORE = new PlatformStore();
    public static IEchoStore current() {
        return selected == null ? NATIVE_STORE : selected;
    }
    private class PlatformStore implements IEchoStore {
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
