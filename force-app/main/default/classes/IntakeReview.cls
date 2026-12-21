public inherited sharing class IntakeReview implements IAutomationAction {
    public void execute(AutomationContext ctx) {
        List<Task> tasks = new List<Task>();
        for (SObject item : ctx.newRecords) {
            Account a = (Account)item;
            tasks.add(new Task(WhatId=a.Id,Subject='[Intake] Review ' + a.AccountNumber));
        }
        ctx.store.insertRecords(tasks);
    }
}
