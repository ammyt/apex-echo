public interface IEchoSelector {
    IEchoSelector userMode();
    IEchoSelector systemMode();
    IEchoSelector filter(String condition);
    IEchoSelector orderBy(String field);
    IEchoSelector setLimit(Integer limitRecords);
    IEchoSelector bindParams(Map<String, Object> params);
    String toSOQL();
    IEchoSelector withoutCache();
    IEchoSelector refreshCache();
    Object executeQuery();
}