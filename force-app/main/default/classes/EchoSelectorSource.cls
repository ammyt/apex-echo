// Alternate execution boundary for ammyt/apex-selectors. No global state.
public interface EchoSelectorSource {
    List<SObject> fetchRows(String apiName, String projection, List<String> conditions,
        Map<String,Object> bindings, String sortField, Integer cap);
}
