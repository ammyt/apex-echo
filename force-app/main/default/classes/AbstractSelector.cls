public abstract class AbstractSelector implements ISelector {
    private SelectorSource source;
    private List<String> conditions = new List<String>();
    private String projection;
    private String sortField;

    // Explicit injection overrides the current store for this builder.
    public ISelector usingSource(SelectorSource alternate) {
        Assert.isNotNull(alternate);
        source = alternate;
        return this;
    }

    protected String query;
    protected Integer limitValue;
    protected Map<String, Object> bindParams;
    protected String objectAPIName;
    
    protected AbstractSelector(String objectAPIName) {
        this.objectAPIName = objectAPIName;
        this.bindParams = new Map<String, Object>();
        this.query = generateQueryString(); // Now safe to call because objectAPIName is set
    }
    
    protected AbstractSelector(String objectAPIName, String fields) {
        this.objectAPIName = objectAPIName;
        this.bindParams = new Map<String, Object>();
        this.query = generateQueryString(fields); // Now safe to call because objectAPIName is set
    }
    
    // Dynamically generate the SOQL query string based on the SObject type
    private String generateQueryString() {
        List<String> fieldNames = new List<String>();
        // Corrected: Access fields through getDescribe()
        Map<String, Schema.SObjectField> fieldMap = this.getSObjectType().getDescribe().fields.getMap();
        for (String fieldName : fieldMap.keySet()) {
            fieldNames.add(fieldName);
        }
        return 'SELECT ' + String.join(fieldNames, ',') + ' FROM ' + getSObjectType().getDescribe().getName();
    }

    protected String generateQueryString(String fields) {
        projection = fields;
        return 'SELECT ' + fields + ' FROM ' + getSObjectType().getDescribe().getName();
    }
    
    
    private Schema.SObjectType getSObjectType() {
        return Schema.getGlobalDescribe().get(this.objectAPIName);
    }
	
    
    // Method implementations for ISelector interface
    public ISelector filter(String condition) {
        conditions.add(condition);
        if (this.query.contains('WHERE')) {
            this.query += ' AND ' + condition;
        } else {
            this.query += ' WHERE ' + condition;
        }
        return this;
    }
    
    public ISelector orderBy(String field) {
        sortField = field;
        this.query += ' ORDER BY ' + field;
        return this;
    }
    
    public ISelector setLimit(Integer limitRecords) {
        this.limitValue = limitRecords;
        this.query += ' LIMIT ' + String.valueOf(limitRecords);
        return this;
    }
    
    public ISelector bindParams(Map<String, Object> params) {
        this.bindParams.putAll(params);
        return this;
    }
    
    public Object executeQuery() {
        List<SObject> results;
        SelectorSource provider = source == null ? DataStore.current().source() : source;
        if (provider != null) {
            results = provider.fetchRows(objectAPIName, projection, conditions, bindParams, sortField, limitValue);
        } else {
            results = Database.queryWithBinds(this.query, bindParams, AccessLevel.USER_MODE);
        }

        // Handle the limit value logic as before
        if (this.limitValue == 1) {
            return results.isEmpty() ? null : results[0];
        } else {
            return results;
        }
    }

    public String toSOQL() {
        return this.query;
    }
}