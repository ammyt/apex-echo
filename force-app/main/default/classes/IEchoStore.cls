public interface IEchoStore {
    void insertRecords(List<SObject> rows);
    void updateRecords(List<SObject> rows);
    void deleteRecords(List<SObject> rows);
    EchoSelectorSource source();
}
