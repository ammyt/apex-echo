public with sharing class CustomerService {
    public static void onboard(List<Account> accounts) {
        EchoStore.current().insertRecords(accounts);
    }
    public static List<Task> tasksFor(Set<Id> accountIds) {
        return (List<Task>)EchoSelector.of('Task').over('Id, WhatId, Subject, Description')
            .filter('WhatId IN :accountIds')
            .bindParams(new Map<String,Object>{'accountIds'=>accountIds}).executeQuery();
    }
}
