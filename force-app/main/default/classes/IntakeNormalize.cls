public inherited sharing class IntakeNormalize implements IAutomationAction {
    public void execute(AutomationContext ctx) {
        for (SObject item : ctx.newRecords) {
            Account a = (Account)item;
            if (a.AccountNumber != null) a.AccountNumber = a.AccountNumber.toUpperCase();
        }
    }
}
