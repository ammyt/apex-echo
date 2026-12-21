public interface IDataStore {
    void insertRecords(List<SObject> rows);
    void updateRecords(List<SObject> rows);
    void deleteRecords(List<SObject> rows);
    SelectorSource source();
}
