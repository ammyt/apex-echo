public inherited sharing class IntakeNormalize implements IEchoAction {
    public void execute(EchoContext ctx) {
        for (SObject item : ctx.newRecords) {
            Account a = (Account)item;
            if (a.AccountNumber != null) a.AccountNumber = a.AccountNumber.toUpperCase();
        }
    }
}
