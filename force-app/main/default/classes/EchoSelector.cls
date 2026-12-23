public inherited sharing class EchoSelector extends AbstractEchoSelector {

    // Private constructor to enforce the use of factory method
    private EchoSelector(String objectAPIName) {
        super(objectAPIName);
    }

    // Factory method to instantiate selector with just the object API name
    public static EchoSelector of(String objectAPIName) {
        return new EchoSelector(objectAPIName);
    }

    // Fluent method to specify fields after object is instantiated
    public EchoSelector over(String fields) {
        this.query = generateQueryString(fields);
        return this;
    }
}