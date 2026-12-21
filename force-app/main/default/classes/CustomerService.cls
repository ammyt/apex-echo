public with sharing class CustomerService {
    public static void onboard(List<Account> accounts) {
        DataStore.current().insertRecords(accounts);
    }
    public static List<Task> tasksFor(Set<Id> accountIds) {
        return (List<Task>)Selector.of('Task').over('Id, WhatId, Subject, Description')
            .filter('WhatId IN :accountIds')
            .bindParams(new Map<String,Object>{'accountIds'=>accountIds}).executeQuery();
    }
}
