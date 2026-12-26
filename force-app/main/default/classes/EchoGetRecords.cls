public with sharing class EchoGetRecords {
    private without sharing class BroadRead {
        public Object fetch(IEchoSelector builder) { return builder.executeQuery(); }
    }
    public class Request {
        @InvocableVariable(label='Execution Context' description='Defaults to User Mode. Elevated modes require the matching Echo permission.')
        public String executionMode;
        @InvocableVariable(label='Source records')
        public List<SObject> records;
        @InvocableVariable(label='Source ID or lookup field')
        public String sourceField;
        @InvocableVariable(required=true label='Object to retrieve')
        public String targetObject;
        @InvocableVariable(label='Matching ID or lookup field')
        public String matchField;
        @InvocableVariable(required=true label='Fields to store')
        public String fields;
        @InvocableVariable(label='Source mode')
        public String scopeMode;
        @InvocableVariable(label='Condition settings')
        public String criteriaJson;
        @InvocableVariable(label='Sort by')
        public String sortBy;
        @InvocableVariable(label='Flow text input 1')
        public String input1;
        @InvocableVariable(label='Flow text input 2')
        public String input2;
        @InvocableVariable(label='Flow text input 3')
        public String input3;
        @InvocableVariable(label='Flow text input 4')
        public String input4;
        @InvocableVariable(label='Flow text input 5')
        public String input5;
        @InvocableVariable(label='Flow text input 6')
        public String input6;
        @InvocableVariable(label='Flow text input 7')
        public String input7;
        @InvocableVariable(label='Flow text input 8')
        public String input8;
        @InvocableVariable(label='Decimal input 1') public Decimal numeric1;
        @InvocableVariable(label='Decimal input 2') public Decimal numeric2;
        @InvocableVariable(label='Decimal input 3') public Decimal numeric3;
        @InvocableVariable(label='Decimal input 4') public Decimal numeric4;
        @InvocableVariable(label='Decimal input 5') public Decimal numeric5;
        @InvocableVariable(label='Decimal input 6') public Decimal numeric6;
        @InvocableVariable(label='Decimal input 7') public Decimal numeric7;
        @InvocableVariable(label='Decimal input 8') public Decimal numeric8;
        @InvocableVariable(label='Date input 1') public Date date1;
        @InvocableVariable(label='Date input 2') public Date date2;
        @InvocableVariable(label='Date input 3') public Date date3;
        @InvocableVariable(label='Date input 4') public Date date4;
        @InvocableVariable(label='Date input 5') public Date date5;
        @InvocableVariable(label='Date input 6') public Date date6;
        @InvocableVariable(label='Date input 7') public Date date7;
        @InvocableVariable(label='Date input 8') public Date date8;
        @InvocableVariable(label='Datetime input 1') public Datetime datetime1;
        @InvocableVariable(label='Datetime input 2') public Datetime datetime2;
        @InvocableVariable(label='Datetime input 3') public Datetime datetime3;
        @InvocableVariable(label='Datetime input 4') public Datetime datetime4;
        @InvocableVariable(label='Datetime input 5') public Datetime datetime5;
        @InvocableVariable(label='Datetime input 6') public Datetime datetime6;
        @InvocableVariable(label='Datetime input 7') public Datetime datetime7;
        @InvocableVariable(label='Datetime input 8') public Datetime datetime8;
        @InvocableVariable(label='Boolean input 1') public Boolean boolean1;
        @InvocableVariable(label='Boolean input 2') public Boolean boolean2;
        @InvocableVariable(label='Boolean input 3') public Boolean boolean3;
        @InvocableVariable(label='Boolean input 4') public Boolean boolean4;
        @InvocableVariable(label='Boolean input 5') public Boolean boolean5;
        @InvocableVariable(label='Boolean input 6') public Boolean boolean6;
        @InvocableVariable(label='Boolean input 7') public Boolean boolean7;
        @InvocableVariable(label='Boolean input 8') public Boolean boolean8;
        @InvocableVariable(label='String collection input 1') public List<String> inputList1;
        @InvocableVariable(label='String collection input 2') public List<String> inputList2;
        @InvocableVariable(label='String collection input 3') public List<String> inputList3;
        @InvocableVariable(label='String collection input 4') public List<String> inputList4;
        @InvocableVariable(label='String collection input 5') public List<String> inputList5;
        @InvocableVariable(label='String collection input 6') public List<String> inputList6;
        @InvocableVariable(label='String collection input 7') public List<String> inputList7;
        @InvocableVariable(label='String collection input 8') public List<String> inputList8;
        @InvocableVariable(label='Decimal collection input 1') public List<Decimal> numericList1;
        @InvocableVariable(label='Decimal collection input 2') public List<Decimal> numericList2;
        @InvocableVariable(label='Decimal collection input 3') public List<Decimal> numericList3;
        @InvocableVariable(label='Decimal collection input 4') public List<Decimal> numericList4;
        @InvocableVariable(label='Decimal collection input 5') public List<Decimal> numericList5;
        @InvocableVariable(label='Decimal collection input 6') public List<Decimal> numericList6;
        @InvocableVariable(label='Decimal collection input 7') public List<Decimal> numericList7;
        @InvocableVariable(label='Decimal collection input 8') public List<Decimal> numericList8;
        @InvocableVariable(label='Date collection input 1') public List<Date> dateList1;
        @InvocableVariable(label='Date collection input 2') public List<Date> dateList2;
        @InvocableVariable(label='Date collection input 3') public List<Date> dateList3;
        @InvocableVariable(label='Date collection input 4') public List<Date> dateList4;
        @InvocableVariable(label='Date collection input 5') public List<Date> dateList5;
        @InvocableVariable(label='Date collection input 6') public List<Date> dateList6;
        @InvocableVariable(label='Date collection input 7') public List<Date> dateList7;
        @InvocableVariable(label='Date collection input 8') public List<Date> dateList8;
        @InvocableVariable(label='Datetime collection input 1') public List<Datetime> datetimeList1;
        @InvocableVariable(label='Datetime collection input 2') public List<Datetime> datetimeList2;
        @InvocableVariable(label='Datetime collection input 3') public List<Datetime> datetimeList3;
        @InvocableVariable(label='Datetime collection input 4') public List<Datetime> datetimeList4;
        @InvocableVariable(label='Datetime collection input 5') public List<Datetime> datetimeList5;
        @InvocableVariable(label='Datetime collection input 6') public List<Datetime> datetimeList6;
        @InvocableVariable(label='Datetime collection input 7') public List<Datetime> datetimeList7;
        @InvocableVariable(label='Datetime collection input 8') public List<Datetime> datetimeList8;
        @InvocableVariable(label='Boolean collection input 1') public List<Boolean> booleanList1;
        @InvocableVariable(label='Boolean collection input 2') public List<Boolean> booleanList2;
        @InvocableVariable(label='Boolean collection input 3') public List<Boolean> booleanList3;
        @InvocableVariable(label='Boolean collection input 4') public List<Boolean> booleanList4;
        @InvocableVariable(label='Boolean collection input 5') public List<Boolean> booleanList5;
        @InvocableVariable(label='Boolean collection input 6') public List<Boolean> booleanList6;
        @InvocableVariable(label='Boolean collection input 7') public List<Boolean> booleanList7;
        @InvocableVariable(label='Boolean collection input 8') public List<Boolean> booleanList8;
        @InvocableVariable(label='Sort direction')
        public String sorting;
        @InvocableVariable(label='Maximum records per interview')
        public Integer maxRows;
    }
    private static Map<String,Object> inputs(Request req) {
        Map<String,Object> valuesByName=new Map<String,Object>{
            'input'=>new List<String>{req.input1,req.input2,req.input3,req.input4,req.input5,req.input6,req.input7,req.input8}
        };
        if(req.numeric1!=null) valuesByName.put('numeric1',req.numeric1);
        if(req.numeric2!=null) valuesByName.put('numeric2',req.numeric2);
        if(req.numeric3!=null) valuesByName.put('numeric3',req.numeric3);
        if(req.numeric4!=null) valuesByName.put('numeric4',req.numeric4);
        if(req.numeric5!=null) valuesByName.put('numeric5',req.numeric5);
        if(req.numeric6!=null) valuesByName.put('numeric6',req.numeric6);
        if(req.numeric7!=null) valuesByName.put('numeric7',req.numeric7);
        if(req.numeric8!=null) valuesByName.put('numeric8',req.numeric8);
        if(req.date1!=null) valuesByName.put('date1',req.date1);
        if(req.date2!=null) valuesByName.put('date2',req.date2);
        if(req.date3!=null) valuesByName.put('date3',req.date3);
        if(req.date4!=null) valuesByName.put('date4',req.date4);
        if(req.date5!=null) valuesByName.put('date5',req.date5);
        if(req.date6!=null) valuesByName.put('date6',req.date6);
        if(req.date7!=null) valuesByName.put('date7',req.date7);
        if(req.date8!=null) valuesByName.put('date8',req.date8);
        if(req.datetime1!=null) valuesByName.put('datetime1',req.datetime1);
        if(req.datetime2!=null) valuesByName.put('datetime2',req.datetime2);
        if(req.datetime3!=null) valuesByName.put('datetime3',req.datetime3);
        if(req.datetime4!=null) valuesByName.put('datetime4',req.datetime4);
        if(req.datetime5!=null) valuesByName.put('datetime5',req.datetime5);
        if(req.datetime6!=null) valuesByName.put('datetime6',req.datetime6);
        if(req.datetime7!=null) valuesByName.put('datetime7',req.datetime7);
        if(req.datetime8!=null) valuesByName.put('datetime8',req.datetime8);
        if(req.boolean1!=null) valuesByName.put('boolean1',req.boolean1);
        if(req.boolean2!=null) valuesByName.put('boolean2',req.boolean2);
        if(req.boolean3!=null) valuesByName.put('boolean3',req.boolean3);
        if(req.boolean4!=null) valuesByName.put('boolean4',req.boolean4);
        if(req.boolean5!=null) valuesByName.put('boolean5',req.boolean5);
        if(req.boolean6!=null) valuesByName.put('boolean6',req.boolean6);
        if(req.boolean7!=null) valuesByName.put('boolean7',req.boolean7);
        if(req.boolean8!=null) valuesByName.put('boolean8',req.boolean8);
        if(req.inputList1!=null) valuesByName.put('inputList1',req.inputList1);
        if(req.inputList2!=null) valuesByName.put('inputList2',req.inputList2);
        if(req.inputList3!=null) valuesByName.put('inputList3',req.inputList3);
        if(req.inputList4!=null) valuesByName.put('inputList4',req.inputList4);
        if(req.inputList5!=null) valuesByName.put('inputList5',req.inputList5);
        if(req.inputList6!=null) valuesByName.put('inputList6',req.inputList6);
        if(req.inputList7!=null) valuesByName.put('inputList7',req.inputList7);
        if(req.inputList8!=null) valuesByName.put('inputList8',req.inputList8);
        if(req.numericList1!=null) valuesByName.put('numericList1',req.numericList1);
        if(req.numericList2!=null) valuesByName.put('numericList2',req.numericList2);
        if(req.numericList3!=null) valuesByName.put('numericList3',req.numericList3);
        if(req.numericList4!=null) valuesByName.put('numericList4',req.numericList4);
        if(req.numericList5!=null) valuesByName.put('numericList5',req.numericList5);
        if(req.numericList6!=null) valuesByName.put('numericList6',req.numericList6);
        if(req.numericList7!=null) valuesByName.put('numericList7',req.numericList7);
        if(req.numericList8!=null) valuesByName.put('numericList8',req.numericList8);
        if(req.dateList1!=null) valuesByName.put('dateList1',req.dateList1);
        if(req.dateList2!=null) valuesByName.put('dateList2',req.dateList2);
        if(req.dateList3!=null) valuesByName.put('dateList3',req.dateList3);
        if(req.dateList4!=null) valuesByName.put('dateList4',req.dateList4);
        if(req.dateList5!=null) valuesByName.put('dateList5',req.dateList5);
        if(req.dateList6!=null) valuesByName.put('dateList6',req.dateList6);
        if(req.dateList7!=null) valuesByName.put('dateList7',req.dateList7);
        if(req.dateList8!=null) valuesByName.put('dateList8',req.dateList8);
        if(req.datetimeList1!=null) valuesByName.put('datetimeList1',req.datetimeList1);
        if(req.datetimeList2!=null) valuesByName.put('datetimeList2',req.datetimeList2);
        if(req.datetimeList3!=null) valuesByName.put('datetimeList3',req.datetimeList3);
        if(req.datetimeList4!=null) valuesByName.put('datetimeList4',req.datetimeList4);
        if(req.datetimeList5!=null) valuesByName.put('datetimeList5',req.datetimeList5);
        if(req.datetimeList6!=null) valuesByName.put('datetimeList6',req.datetimeList6);
        if(req.datetimeList7!=null) valuesByName.put('datetimeList7',req.datetimeList7);
        if(req.datetimeList8!=null) valuesByName.put('datetimeList8',req.datetimeList8);
        if(req.booleanList1!=null) valuesByName.put('booleanList1',req.booleanList1);
        if(req.booleanList2!=null) valuesByName.put('booleanList2',req.booleanList2);
        if(req.booleanList3!=null) valuesByName.put('booleanList3',req.booleanList3);
        if(req.booleanList4!=null) valuesByName.put('booleanList4',req.booleanList4);
        if(req.booleanList5!=null) valuesByName.put('booleanList5',req.booleanList5);
        if(req.booleanList6!=null) valuesByName.put('booleanList6',req.booleanList6);
        if(req.booleanList7!=null) valuesByName.put('booleanList7',req.booleanList7);
        if(req.booleanList8!=null) valuesByName.put('booleanList8',req.booleanList8);
        return valuesByName;
    }
    public class Result {
        @InvocableVariable(label='Records')
        public List<SObject> matches;
    }
    private static String keyField(Schema.SObjectType kind,String field,Boolean strict) {
        Schema.SObjectField token = EchoDescribe.resolveField(kind.getDescribe().fields.getMap(),field);
        if (token!=null) {
            Schema.DescribeFieldResult info = token.getDescribe();
            if (strict && !EchoStore.readable(info)) throw new EchoEngine.ConfigurationException('No read access to '+kind.getDescribe().getName()+'.'+field);
            if (info.getType()==Schema.DisplayType.ID || info.getType()==Schema.DisplayType.REFERENCE) return info.getName();
        }
        throw new EchoEngine.ConfigurationException('Choose an ID or lookup field on '+kind.getDescribe().getName());
    }
    @InvocableMethod(label='Echo - Get Records' category='Echo'
        description='Filter and sort records or match a collection of related IDs. Use once outside loops.'
        configurationEditor='c-echo-get-editor')
    public static List<Result> run(List<Request> requests) {
        List<Result> results = new List<Result>();
        if (requests.isEmpty()) return results;
        Request first = requests[0];
        String mode=EchoActionAccess.resolve(first.executionMode);
        Boolean strict = mode == EchoActionAccess.USER_MODE;
        Schema.SObjectType target = EchoDescribe.resolve(first.targetObject);
        if (target==null) throw new EchoEngine.ConfigurationException('Unknown object '+first.targetObject+'. Check API name and namespace.');
        if (strict && !EchoStore.readable(target.getDescribe())) throw new EchoEngine.ConfigurationException('No read access to '+first.targetObject);
        if (!target.getDescribe().isQueryable()) throw new EchoEngine.ConfigurationException('Object cannot be queried '+first.targetObject);
        if (String.isBlank(first.fields)) throw new EchoEngine.ConfigurationException('Select fields on '+first.targetObject);
        String api = target.getDescribe().getName();
        Boolean related = first.scopeMode!='OBJECT';
        if (related && String.isNotBlank(first.scopeMode) && first.scopeMode!='RELATED') {
            throw new EchoEngine.ConfigurationException('Invalid source mode');
        }
        String matchKey = related ? keyField(target,first.matchField,strict) : null;
        Set<String> projection = new Set<String>{'Id'};
        if (related) projection.add(matchKey);
        Map<String,Schema.SObjectField> fields = target.getDescribe().fields.getMap();
        for (String token : first.fields.split(',')) {
            Schema.SObjectField f = EchoDescribe.resolveField(fields,token.trim());
            if (f==null) throw new EchoEngine.ConfigurationException('Unknown field '+api+'.'+token);
            if (strict && !EchoStore.readable(f.getDescribe())) throw new EchoEngine.ConfigurationException('No read access to '+api+'.'+token);
            projection.add(f.getDescribe().getName());
        }
        List<EchoRecordFilter> plans=new List<EchoRecordFilter>();
        Map<String,EchoRecordFilter> uniquePlans=new Map<String,EchoRecordFilter>();
        String config=JSON.serialize(first.criteriaJson);
        Set<Id> ids = new Set<Id>();
        List<Set<Id>> groups = new List<Set<Id>>();
        Schema.SObjectType sourceKind;
        String sourceKey;
        for (Request req : requests) {
            if (EchoActionAccess.normalize(req.executionMode)!=mode || req.targetObject!=api || (related && req.matchField!=matchKey) || req.fields!=first.fields ||
                req.sourceField!=first.sourceField || req.sorting!=first.sorting ||
                req.scopeMode!=first.scopeMode || req.sortBy!=first.sortBy ||
                !config.equals(JSON.serialize(req.criteriaJson)) ||
                (req.maxRows!=null && (req.maxRows<1 || req.maxRows>50000))) {
                throw new EchoEngine.ConfigurationException('Use one configuration per action and a limit of 1 to 50000');
            }
            Map<String,Object> supplied=inputs(req);
            String signature=JSON.serialize(supplied);
            if(!uniquePlans.containsKey(signature)){
                try {
                    uniquePlans.put(signature,new EchoRecordFilter(fields,first.criteriaJson,supplied,
                    first.sortBy,first.sorting,'i'+uniquePlans.size()+'_',mode));
                } catch (EchoEngine.ConfigurationException ex) {
                    throw new EchoEngine.ConfigurationException('Get Records ['+api+'] '+ex.getMessage(), ex);
                }
            }
            plans.add(uniquePlans.get(signature));
            Set<Id> part = new Set<Id>();
            if (related && req.records!=null) {
                for (SObject item : req.records) {
                    if (sourceKind==null) {
                        sourceKind=item.getSObjectType();
                        sourceKey=keyField(sourceKind,req.sourceField,strict);
                    }
                    if (item.getSObjectType()!=sourceKind) throw new EchoEngine.ConfigurationException('Mixed source types');
                    Id value = (Id)item.get(sourceKey);
                    if (value!=null) part.add(value);
                }
            }
            ids.addAll(part);
            groups.add(part);
        }
        EchoRecordFilter plan=plans[0];
        Boolean local=EchoStore.current().source()!=null;
        Boolean separate=uniquePlans.size()>1 && plan.clause()!=null;
        Boolean indexed=separate && plan.simpleTextEquality();
        Boolean evaluate=local || separate;
        List<SObject> found=new List<SObject>();
        if (!related || !ids.isEmpty()) {
            Set<String> cols=projection.clone();
            if(evaluate) cols.addAll(plan.needed);
            EchoSelector builder=EchoSelector.of(api).over(String.join(new List<String>(cols),','));
            if (strict) builder.userMode();
            else builder.systemMode();
            if(related) builder.filter(matchKey+' IN :ids').bindParams(new Map<String,Object>{'ids'=>ids});
            Integer cap=requests.size()==1 ? first.maxRows : null;
            if(!local){
                if(indexed){
                    Set<String> terms=new Set<String>();
                    for(EchoRecordFilter item:uniquePlans.values()) terms.add(item.mergeValue());
                    builder.filter(plan.mergeField()+' IN :terms').bindParams(new Map<String,Object>{'terms'=>terms});
                } else if(plan.clause()!=null){
                    List<String> clauses=new List<String>();
                    for(EchoRecordFilter item:uniquePlans.values()){
                        clauses.add(item.clause());
                        builder.bindParams(item.binds);
                    }
                    builder.filter('('+String.join(clauses,' OR ')+')');
                }
                if(plan.orderClause!=null) builder.orderBy(plan.orderClause);
                if(cap!=null) builder.setLimit(cap);
                if(builder.toSOQL().length()>95000) throw new EchoEngine.ConfigurationException('Combined query too large. Simplify the filter or reduce the batch.');
            }
            Object resultRows=mode==EchoActionAccess.SYSTEM_WITHOUT_SHARING ? new BroadRead().fetch(builder) : builder.executeQuery();
            if(resultRows!=null){
                if(!local && cap==1) found.add((SObject)resultRows);
                else found=(List<SObject>)resultRows;
            }
            if(local && plan.sortColumn!=null) found.sort(plan);
        }
        Map<String,List<SObject>> buckets=new Map<String,List<SObject>>();
        if(indexed){
            for(SObject row:found){
                String k=plan.mergeKey(row);
                if(k==null) continue;
                if(!buckets.containsKey(k)) buckets.put(k,new List<SObject>());
                buckets.get(k).add(row);
            }
        }
        Type resultType=Type.forName('List<'+api+'>');
        for(Integer i=0;i<requests.size();i++){
            Result res=new Result();
            res.matches=(List<SObject>)resultType.newInstance();
            List<SObject> candidates=indexed?buckets.get(plans[i].mergeValue().toLowerCase()):found;
            if(candidates!=null) for(SObject row:candidates){
                if(related && !groups[i].contains((Id)row.get(matchKey))) continue;
                if(evaluate && !indexed && !plans[i].matches(row)) continue;
                SObject item=row;
                if(evaluate){
                    item=target.newSObject(row.Id);
                    for(String f:projection) if(f!='Id') item.put(f,row.get(f));
                }
                res.matches.add(item);
                if(requests[i].maxRows!=null && res.matches.size()>=requests[i].maxRows) break;
            }
            results.add(res);
        }
        return results;
    }
    @AuraEnabled(cacheable=true)
    public static Map<String,String> objectLabels() {
        Map<String,String> options = new Map<String,String>();
        for (Schema.SObjectType token : Schema.getGlobalDescribe().values()) {
            Schema.DescribeSObjectResult d = token.getDescribe(SObjectDescribeOptions.DEFERRED);
            if (d.isAccessible() && d.isQueryable() && !d.isCustomSetting() && !d.getName().endsWith('__mdt')) {
                options.put(d.getName(),d.getLabel());
            }
        }
        return options;
    }
    @AuraEnabled(cacheable=true)
    public static List<Map<String,String>> fieldOptions(String apiName) {
        List<Map<String,String>> options = new List<Map<String,String>>();
        Schema.SObjectType token = EchoDescribe.resolve(apiName);
        if (token==null || !token.getDescribe().isAccessible()) return options;
        for (Schema.SObjectField f : token.getDescribe().fields.getMap().values()) {
            Schema.DescribeFieldResult d=f.getDescribe();
            if (!d.isAccessible()) continue;
            String familyName=EchoRecordFilter.family(d);
            Boolean hasParent=d.getType()==Schema.DisplayType.REFERENCE && d.getReferenceTo().size()==1 &&
                d.getRelationshipName()!=null && d.getReferenceTo()[0].getDescribe().isAccessible();
            options.add(new Map<String,String>{'family'=>familyName,
                'parent'=>hasParent?d.getReferenceTo()[0].getDescribe().getName():null,
                'relationship'=>hasParent?d.getRelationshipName():null,
                'filterable'=>String.valueOf(familyName!=null && d.isFilterable()),
                'sortable'=>String.valueOf(familyName!=null && familyName!='picklist' && d.isSortable()),
                'label'=>d.getLabel()+' ('+d.getName()+')','value'=>d.getName(),
                'key'=>String.valueOf(d.getType()==Schema.DisplayType.ID || d.getType()==Schema.DisplayType.REFERENCE),
                'editable'=>String.valueOf(d.getName()!='Id' && !d.isCalculated() && !d.isAutoNumber() && (d.isCreateable() || d.isUpdateable()))});
        }
        return options;
    }
}
