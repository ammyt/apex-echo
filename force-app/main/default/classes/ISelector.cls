public interface ISelector {
    ISelector filter(String condition);
    ISelector orderBy(String field);
    ISelector setLimit(Integer limitRecords);
    ISelector bindParams(Map<String, Object> params);
    String toSOQL();
    ISelector withoutCache();
    ISelector refreshCache();
    Object executeQuery();
}