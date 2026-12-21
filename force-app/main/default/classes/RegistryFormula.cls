public inherited sharing class RegistryFormula {
    private static final String QUOTED = '"(?:\\\\.|[^"\\\\])*"';
    private static final String IDENT = '[A-Za-z][A-Za-z0-9_]*';
    // Match strings first so that tokens in quoted text are never rewritten.
    private static final Pattern TOKENS = Pattern.compile('(?i)' + QUOTED +
        '|\\$[a-z][a-z0-9_]*(?:\\.'+IDENT+')*' +
        '|\\bISNEW\\s*\\(\\s*\\)' +
        '|\\bISCHANGED\\s*\\(\\s*('+IDENT+')\\s*\\)' +
        '|\\bPRIORVALUE\\s*\\(\\s*('+IDENT+')\\s*\\)\\s*((?:<>|!=|<=|>=|=|<|>)\\s*(?:'+QUOTED+'|-?[0-9]+(?:\\.[0-9]+)?|TRUE|FALSE))(?=\\s*(?:$|[,)]|&&|\\|\\|))' +
        '|\\b(?:ISNEW|ISCHANGED|PRIORVALUE)\\s*\\(' +
        '|\\b'+IDENT+'(?:\\.'+IDENT+')+');
    private static Map<String,RegistryFormula> plans = new Map<String,RegistryFormula>();
    private Type rowType;
    private String operation;
    private RegistryParents parents;
    private Set<String> parentPaths=new Set<String>();
    public void collectParents(RegistryParents batch) {
        for (String path : parentPaths) batch.addPath(path);
    }
    private List<String> pieces = new List<String>();
    private List<String> testFields = new List<String>();
    private List<FormulaEval.FormulaInstance> oldPredicates = new List<FormulaEval.FormulaInstance>();
    private Map<String,FormulaEval.FormulaInstance> variants = new Map<String,FormulaEval.FormulaInstance>();

    public static RegistryFormula plan(String api,String op,String expression) {
        String key = api + ':' + op + ':' + expression;
        if (!plans.containsKey(key)) plans.put(key,new RegistryFormula(api,op,expression));
        return plans.get(key);
    }
    private FormulaEval.FormulaInstance build(String expr) {
        return System.Formula.builder().withType(rowType)
            .withGlobalVariables(FormulaEval.FormulaGlobal.values())
            .withReturnType(FormulaEval.FormulaReturnType.BOOLEAN)
            .withFormula(expr).build();
    }
    private RegistryFormula(String api,String op,String expr) {
        operation = op;
        rowType = System.Type.forName('Schema.' + api);
        if (rowType == null) throw new AutomationEngine.ConfigurationException('Cannot resolve formula type ' + api);
        Schema.SObjectType token = ((SObject)rowType.newInstance()).getSObjectType();
        parents = new RegistryParents(token);
        String unquoted = expr.replaceAll(QUOTED,'');
        if (expr.length()>255 || unquoted.contains('/*') || unquoted.contains('\'') || unquoted.contains('"')) {
            throw new AutomationEngine.ConfigurationException('Use up to 255 characters, double-quoted strings and no comments.');
        }
        if (Pattern.compile('(?:[a-zA-Z_]\\w*\\s+\\.|\\.\\s+[a-zA-Z_])').matcher(unquoted).find()) {
            throw new AutomationEngine.ConfigurationException('Remove spaces around relationship dots');
        }
        Matcher m = TOKENS.matcher(expr);
        Integer pos = 0;
        String part = '';
        while (m.find()) {
            String word = m.group();
            part += expr.substring(pos,m.start());
            pos = m.end();
            if (word.startsWith('"') || word.startsWith('$')) {
                part += word;
            } else if (m.group(1) != null || m.group(2) != null) {
                String field = m.group(1) == null ? m.group(2) : m.group(1);
                if (!token.getDescribe().fields.getMap().containsKey(field)) {
                    throw new AutomationEngine.ConfigurationException('Unknown field ' + field);
                }
                if (testFields.size()>=3) throw new AutomationEngine.ConfigurationException('At most three change or prior checks per expression');
                if (m.group(2) != null) {
                    String prefix = part.trim();
                    if (prefix.length()>0 && !prefix.endsWith('(') && !prefix.endsWith(',') &&
                        !prefix.endsWith('&&') && !prefix.endsWith('||')) {
                        throw new AutomationEngine.ConfigurationException('Use PRIORVALUE as a complete comparison');
                    }
                }
                pieces.add(part);
                part = '';
                testFields.add(field);
                oldPredicates.add(m.group(2)==null ? null : build(field+' '+m.group(3)));
            } else if (word.contains('(')) {
                if (!word.toUpperCase().startsWith('ISNEW') || !word.endsWith(')')) {
                    throw new AutomationEngine.ConfigurationException('Use ISNEW(), ISCHANGED(Field) or PRIORVALUE(Field) = "text"');
                }
                part += (op=='INSERT' ? 'TRUE' : 'FALSE');
            } else {
                parents.addPath(word);
                parentPaths.add(word);
                part += word;
            }
        }
        pieces.add(part + expr.substring(pos));
        if (parents.edges()>5) throw new AutomationEngine.ConfigurationException('Maximum five distinct parent links per expression');
        String sample = String.join(pieces,'(FALSE)');
        variants.put(sample,build(sample));
    }
    public List<Boolean> evaluateRows(List<SObject> rows,Map<Id,SObject> prior) {
        return evaluatePrepared(parents.prepare(rows),prior);
    }
    public List<Boolean> evaluatePrepared(List<SObject> rows,Map<Id,SObject> prior) {
        List<Boolean> results = new List<Boolean>();
        for (SObject item : rows) {
            SObject previous = operation=='UPDATE' && prior!=null ? prior.get(item.Id) : null;
            if (operation=='UPDATE' && !testFields.isEmpty() && previous==null) {
                throw new AutomationEngine.ConfigurationException('Missing previous row on update');
            }
            String expr = pieces[0];
            for (Integer i=0;i<testFields.size();i++) {
                Boolean flag = false;
                if (oldPredicates[i]!=null) {
                    flag = (Boolean)oldPredicates[i].evaluate(previous==null ? item : previous);
                } else if (previous!=null) {
                    Object a = item.get(testFields[i]), b = previous.get(testFields[i]);
                    flag = a instanceof String && b instanceof String ? !((String)a).equals((String)b) : a!=b;
                }
                expr += (flag ? '(TRUE)' : '(FALSE)') + pieces[i+1];
            }
            if (!variants.containsKey(expr)) variants.put(expr,build(expr));
            results.add((Boolean)variants.get(expr).evaluate(item)==true);
        }
        return results;
    }
}
