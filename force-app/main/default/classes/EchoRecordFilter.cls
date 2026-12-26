// Both the selector and the memory evaluator consume the same validated tree.
public with sharing class EchoRecordFilter implements Comparator<SObject> {
    public class Spec {
        public String logic;
        public List<Condition> conditions;
    }
    public class Condition {
        public String field;
        public String op;
        public String value;
        public Integer slot;
        public String binding;
    }
    private static final Map<String,String> OPS = new Map<String,String>{
        'in'=>'IN', 'notIn'=>'NOT IN', 'eq'=>'=', 'ne'=>'!=', 'lt'=>'<', 'gt'=>'>', 'le'=>'<=', 'ge'=>'>=',
        'contains'=>'LIKE', 'starts'=>'LIKE', 'ends'=>'LIKE', 'blank'=>'=', 'filled'=>'!='
    };
    public static String family(Schema.DescribeFieldResult d) {
        String kind=String.valueOf(d.getType()).toUpperCase();
        if (new Set<String>{'STRING','EMAIL','PHONE','URL','TEXTAREA'}.contains(kind)) return 'text';
        if (new Set<String>{'CURRENCY','DOUBLE','INTEGER','LONG','PERCENT'}.contains(kind)) return 'numeric';
        if (kind=='ID' || kind=='REFERENCE') return 'key';
        if (kind=='DATE'||kind=='DATETIME'||kind=='BOOLEAN'||kind=='PICKLIST') return kind.toLowerCase();
        return null;
    }
    private static void check(Boolean ok,String msg) {
        if (!ok) throw new EchoEngine.ConfigurationException(msg);
    }
    private static Object typed(String familyName,String raw) {
        check(!String.isBlank(raw),'Set a value or use Is Null.');
        try {
            if (familyName=='numeric') return Decimal.valueOf(raw);
            if (familyName=='key') return Id.valueOf(raw);
            if (familyName=='date') return Date.valueOf(raw);
            if (familyName=='datetime') return Datetime.valueOfGmt(raw.replace('T',' ').replace('Z',''));
            if (familyName=='boolean') {
                check(raw=='true'||raw=='false','Use true or false.');
                return Boolean.valueOf(raw);
            }
            return raw;
        } catch (Exception ex) {
            throw new EchoEngine.ConfigurationException('Invalid '+familyName+' value. Check the filter.');
        }
    }
    private static Integer delta(Object a,Object b,String kind) {
        if (a==null || b==null) return a==b ? 0 : (a==null ? -1 : 1);
        if (kind=='numeric') {
            Decimal x=Decimal.valueOf(String.valueOf(a)), y=Decimal.valueOf(String.valueOf(b));
            return x==y ? 0 : (x<y ? -1 : 1);
        }
        if (kind=='date') return ((Date)b).daysBetween((Date)a);
        if (kind=='datetime') {
            Long x=((Datetime)a).getTime(), y=((Datetime)b).getTime();
            return x==y ? 0 : (x<y ? -1 : 1);
        }
        if (kind=='key') return String.valueOf((Id)a).compareTo(String.valueOf((Id)b));
        return String.valueOf(a).toLowerCase().compareTo(String.valueOf(b).toLowerCase());
    }
    public static Schema.DescribeFieldResult parentLink(Map<String,Schema.SObjectField> fields,String segment) {
        return parentLink(fields,segment,true);
    }
    public static Schema.DescribeFieldResult parentLink(Map<String,Schema.SObjectField> fields,String segment,Boolean strict) {
        for(Schema.SObjectField f:fields.values()) {
            Schema.DescribeFieldResult d=f.getDescribe();
            if(d.getType()!=Schema.DisplayType.REFERENCE || d.getRelationshipName()!=segment) continue;
            check(!strict || EchoStore.readable(d),'No read access to relationship '+segment);
            check(d.getReferenceTo().size()==1,'Unsupported polymorphic relationship '+segment);
            check(!strict || EchoStore.readable(d.getReferenceTo()[0].getDescribe()),'No read access to related object for '+segment);
            return d;
        }
        throw new EchoEngine.ConfigurationException('Unknown relationship '+segment+'. Check its API name and namespace.');
    }
    private static Schema.DescribeFieldResult resolve(Map<String,Schema.SObjectField> fields,Node n,String path,Boolean strict) {
        check(path==null || path.countMatches('.')<=3,'Unsupported traversal '+path+'. Use at most three parent links.');
        check(path!=null && Pattern.matches('[a-zA-Z][a-zA-Z0-9_]*(\\.[a-zA-Z][a-zA-Z0-9_]*){0,3}',path),'Invalid filter path');
        List<String> parts=path.split('\\.');
        n.api='';
        for(Integer j=0;j<parts.size()-1;j++){
            Schema.DescribeFieldResult link=parentLink(fields,parts[j],strict);
            n.parents.add(link.getRelationshipName());
            n.api+=link.getRelationshipName()+'.';
            fields=link.getReferenceTo()[0].getDescribe().fields.getMap();
        }
        Schema.SObjectField token=EchoDescribe.resolveField(fields,parts[parts.size()-1]);
        check(token!=null,'Unknown field '+path+'. Check the API name, namespace and enabled features.');
        Schema.DescribeFieldResult d=token.getDescribe();
        n.leaf=d.getName();
        n.api+=n.leaf;
        return d;
    }
    private static String normalized(Object v,String kind) {
        if(kind=='numeric') return String.valueOf(Decimal.valueOf(String.valueOf(v)).stripTrailingZeros());
        if(kind=='datetime') return String.valueOf(((Datetime)v).getTime());
        if(kind=='key') return String.valueOf((Id)v);
        return String.valueOf(v).toLowerCase();
    }
    private static Object collectionValue(Object raw,Node n) {
        check(raw!=null,'Select a populated or empty collection.');
        List<String> texts=new List<String>();
        List<Id> ids=new List<Id>();
        if(n.kind=='key'||n.kind=='picklist'||n.kind=='text'){
            for(String v:(List<String>)raw){
                Object item=typed(n.kind,v);
                if(n.kind=='key') ids.add((Id)item);
                else texts.add(v);
                n.members.add(normalized(item,n.kind));
            }
            if(n.kind=='key') return ids;
            return texts;
        }
        List<Object> items=new List<Object>();
        if(n.kind=='numeric') { for(Decimal v:(List<Decimal>)raw) items.add(v); }
        else if(n.kind=='date') { for(Date v:(List<Date>)raw) items.add(v); }
        else if(n.kind=='datetime') { for(Datetime v:(List<Datetime>)raw) items.add(v); }
        else { for(Boolean v:(List<Boolean>)raw) items.add(v); }
        for(Object item:items){
            check(item!=null,'Remove null items from the collection.');
            n.members.add(normalized(item,n.kind));
        }
        return raw;
    }
    private class Node {
        String clause, api, op, kind;
        Object rhs;
        String leaf;
        List<String> parents=new List<String>();
        Set<String> members=new Set<String>();
        Object readValue(SObject row){
            for(String segment:parents){
                row=row.getSObject(segment);
                if(row==null) return null;
            }
            return row.get(leaf);
        }
        Node leftNode,rightNode;
        Boolean accepts(SObject row) {
            if (op=='AND') return leftNode.accepts(row) && rightNode.accepts(row);
            if (op=='OR') return leftNode.accepts(row) || rightNode.accepts(row);
            Object lhs=readValue(row);
            if(op=='in'||op=='notIn'){
                Boolean hit=lhs!=null && members.contains(normalized(lhs,kind));
                return op=='in'?hit:!hit;
            }
            if (op=='blank') return lhs==null;
            if (op=='filled') return lhs!=null;
            if (lhs==null) return op=='ne';
            if (kind=='text' && OPS.get(op)=='LIKE') {
                String s=String.valueOf(lhs).toLowerCase(), v=String.valueOf(rhs).toLowerCase();
                if (op=='starts') return s.startsWith(v);
                if (op=='ends') return s.endsWith(v);
                return s.contains(v);
            }
            Integer diff=delta(lhs,rhs,kind);
            if (op=='eq') return diff==0;
            if (op=='ne') return diff!=0;
            if (op=='lt') return diff<0;
            if (op=='le') return diff<=0;
            if (op=='gt') return diff>0;
            return diff>=0;
        }
    }
    private Node root;
    private List<Node> leaves=new List<Node>();
    private List<String> tokens;
    private Integer tokenIndex=0;
    private Set<Integer> used=new Set<Integer>();
    public Map<String,Object> binds = new Map<String,Object>();
    public Set<String> needed = new Set<String>();
    public String sortColumn;
    private String sortFamily;
    private Boolean descending;
    public String orderClause;
    public String clause() { return root==null ? null : root.clause; }
    private Node combine(Node a,Node b,String op) {
        Node branch=new Node();
        branch.leftNode=a; branch.rightNode=b; branch.op=op;
        branch.clause='('+a.clause+' '+op+' '+b.clause+')';
        return branch;
    }
    private Boolean take(String t) {
        if (tokenIndex>=tokens.size() || tokens[tokenIndex]!=t) return false;
        tokenIndex++; return true;
    }
    private Node atom() {
        if (take('(')) {
            Node n=expression();
            check(take(')'),'Missing closing parenthesis.');
            return n;
        }
        check(tokenIndex<tokens.size() && Pattern.matches('[1-8]',tokens[tokenIndex]),'Expected a condition number.');
        Integer idx=Integer.valueOf(tokens[tokenIndex])-1;
        tokenIndex++;
        check(idx<leaves.size(),'Unknown condition number.');
        used.add(idx);
        return leaves[idx];
    }
    private Node conjunction() {
        Node n=atom();
        while (take('AND')) n=combine(n,atom(),'AND');
        return n;
    }
    private Node expression() {
        Node n=conjunction();
        while (take('OR')) n=combine(n,conjunction(),'OR');
        return n;
    }
    public EchoRecordFilter(Map<String,Schema.SObjectField> fields,String jsonSpec,
            List<String> resources,String sortBy,String direction) {
        this(fields,jsonSpec,new Map<String,Object>{'input'=>resources},sortBy,direction,'');
    }
    public EchoRecordFilter(Map<String,Schema.SObjectField> fields,String jsonSpec,
            Map<String,Object> resources,String sortBy,String direction,String bindPrefix) {
        this(fields,jsonSpec,resources,sortBy,direction,bindPrefix,EchoActionAccess.USER_MODE);
    }
    public EchoRecordFilter(Map<String,Schema.SObjectField> fields,String jsonSpec,
            Map<String,Object> resources,String sortBy,String direction,String bindPrefix,String executionMode) {
        Boolean strict = executionMode != EchoActionAccess.SYSTEM_WITH_SHARING && executionMode != EchoActionAccess.SYSTEM_WITHOUT_SHARING;
        if (String.isNotBlank(direction)) {
            check(new Set<String>{'ASC','DESC'}.contains(direction),'Invalid sort direction.');
            String column=String.isBlank(sortBy) ? 'Name' : sortBy;
            check(!column.contains('.'),'Relationship sorting is unsupported. Use a direct field.');
            Schema.SObjectField sortToken=EchoDescribe.resolveField(fields,column);
            check(sortToken!=null,'Unknown sort field '+column);
            Schema.DescribeFieldResult d=sortToken.getDescribe();
            sortFamily=family(d);
            check(!strict || EchoStore.readable(d),'No read access to sort field '+column);
            check(d.isSortable(),'Field cannot be sorted '+column);
            check(sortFamily!=null && sortFamily!='picklist','Unsupported sort type '+d.getType()+' for '+column);
            sortColumn=d.getName();
            descending=direction=='DESC';
            orderClause=sortColumn+' '+direction;
            needed.add(sortColumn);
        } else check(String.isBlank(sortBy),'Select a sort direction.');
        if (String.isBlank(jsonSpec)) return;
        check(jsonSpec.length()<=12000,'Filter configuration too long.');
        Spec spec=(Spec)JSON.deserializeStrict(jsonSpec,Spec.class);
        check(spec!=null && spec.conditions!=null && !spec.conditions.isEmpty() && spec.conditions.size()<=8,'Use 1 to 8 conditions.');
        for (Condition c : spec.conditions) {
            check(c!=null && OPS.containsKey(c.op),'Unknown field or operator.');
            
            Node n=new Node();
            Schema.DescribeFieldResult d=resolve(fields,n,c.field,strict); n.kind=family(d); n.op=c.op;
            check(!strict || EchoStore.readable(d),'No read access to filter field '+n.api);
            check(d.isFilterable(),'Field cannot be filtered '+n.api);
            check(n.kind!=null,'Unsupported filter type '+d.getType()+' for '+n.api);
            needed.add(n.api);
            String symbol=OPS.get(c.op);
            String key=bindPrefix+'flt'+leaves.size();
            n.clause=n.api+' '+symbol+' ';
            String binding=c.binding==null?'input':c.binding;
            Boolean many=c.op=='in'||c.op=='notIn';
            String familyKey=(n.kind=='key'||n.kind=='picklist'||n.kind=='text')?'input':n.kind;
            Object resolved;
            if(c.slot!=null){
                check(c.slot>=1 && c.slot<=8,'Invalid resource slot.');
                check(binding==(many?familyKey+'List':familyKey) || (!many && binding=='input'),'Incompatible Flow resource.');
                if(binding=='input') {
                    List<String> vals=(List<String>)resources.get('input');
                    check(c.slot<=vals.size(),'Invalid Flow input slot.');
                    resolved=vals[c.slot-1];
                } else resolved=resources.get(binding+c.slot);
            }
            if(many) {
                check(c.slot!=null,'Select a collection.');
                Object vals=collectionValue(resolved,n);
                if(n.members.isEmpty()) n.clause=c.op=='in'?'Id = null':'Id != null';
                else {
                    binds.put(key,vals);
                    n.clause+=':'+key;
                }
            } else if (c.op=='blank'||c.op=='filled') {
                n.clause+='null';
            } else {
                if (symbol=='LIKE') check(n.kind=='text','Use a text field for this operator.');
                else if (c.op!='eq' && c.op!='ne') check(n.kind=='numeric'||n.kind=='date'||n.kind=='datetime','Use a number or date field.');
                String raw=c.value;
                if(c.slot!=null && binding!='input'){
                    check(resolved!=null,'Set a value or use Is Null.');
                    n.rhs=resolved;
                } else {
                    if(c.slot!=null) raw=(String)resolved;
                    n.rhs=typed(n.kind,raw);
                }
                Object bound=n.rhs;
                if (symbol=='LIKE') {
                    String patternText=raw.replace('\\','\\\\').replace('%','\\%').replace('_','\\_');
                    bound=(c.op=='starts'?'':'%')+patternText+(c.op=='ends'?'':'%');
                }
                binds.put(key,bound);
                n.clause+=':'+key;
            }
            leaves.add(n);
        }
        String logic=String.isBlank(spec.logic)?'AND':spec.logic.trim().toUpperCase();
        if (logic=='AND'||logic=='OR') {
            root=leaves[0];
            for (Integer i=1;i<leaves.size();i++) root=combine(root,leaves[i],logic);
        } else {
            check(logic.length()<=120,'Custom logic is limited to 120 characters.');
            tokens=logic.replace('(',' ( ').replace(')',' ) ').trim().split('\\s+');
            check(tokens.size()<=40,'Simplify custom logic.');
            root=expression();
            check(tokenIndex==tokens.size() && used.size()==leaves.size(),'Reference every condition and use AND, OR and parentheses only.');
        }
    }
    public Integer compare(SObject a,SObject b) {
        Integer diff=delta(a.get(sortColumn),b.get(sortColumn),sortFamily);
        return descending ? -diff : diff;
    }
    public Boolean matches(SObject item) { return root==null || root.accepts(item); }
    public Boolean simpleTextEquality(){
        return root!=null && root.op=='eq' && root.kind=='text';
    }
    public String mergeField(){return root.api;}
    public String mergeValue(){return (String)root.rhs;}
    public String mergeKey(SObject row){
        Object v=root.readValue(row);
        return v==null?null:String.valueOf(v).toLowerCase();
    }
}
