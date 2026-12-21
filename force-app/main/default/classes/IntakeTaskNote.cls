public inherited sharing class IntakeTaskNote implements IAutomationAction {
    public void execute(AutomationContext ctx) {
        for (SObject item : ctx.newRecords) {
            Task review = (Task)item;
            review.Description = 'Account onboarding';
        }
    }
}
