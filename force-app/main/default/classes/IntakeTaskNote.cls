public inherited sharing class IntakeTaskNote implements IEchoAction {
    public void execute(EchoContext ctx) {
        for (SObject item : ctx.newRecords) {
            Task review = (Task)item;
            review.Description = 'Account onboarding';
        }
    }
}
