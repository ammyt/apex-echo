// One handle per exclusion. The stack is local to this Apex transaction.
public inherited sharing class EchoAutomation {
    public enum ActionType { FLOW, APEX, VALIDATION }
    public enum Stage { BEFORE, VALIDATION, AFTER }
    public class BypassException extends Exception {}

    private static EchoAutomation top;
    private EchoAutomation parent;
    private Id actor;
    private String api, kind, phase, actionName;
    private Boolean validation;

    private EchoAutomation(String objectName, String actionType, String stageName, String developerName) {
        api = objectName;
        kind = actionType;
        phase = stageName;
        actionName = developerName;
        validation = kind == 'VALIDATION' || phase == 'VALIDATION';
        if (!FeatureManagement.checkPermission('Echo_Bypass_Automation'))
            throw new BypassException('Missing Echo_Bypass_Automation');
        if (validation && !FeatureManagement.checkPermission('Echo_Bypass_Validation'))
            throw new BypassException('Missing Echo_Bypass_Validation');
        actor = UserInfo.getUserId();
        parent = top;
        top = this;
    }

    private static String objectName(Schema.SObjectType token) {
        if (token == null) throw new BypassException('Object is required');
        return token.getDescribe().getName();
    }
    private static String typeName(ActionType value) {
        if (value == null) throw new BypassException('Action type is required');
        return value.name();
    }
    private static String stageName(Stage value) {
        if (value == null) throw new BypassException('Stage is required');
        return value.name();
    }
    private static EchoAutomation pair(String api, ActionType value, Stage phase) {
        String kind = typeName(value);
        String stageKey = stageName(phase);
        if ((value == ActionType.VALIDATION) != (phase == Stage.VALIDATION))
            throw new BypassException('Invalid action type and stage');
        return new EchoAutomation(api, kind, stageKey, null);
    }

    public static EchoAutomation disable(ActionType value) {
        return new EchoAutomation(null, typeName(value), null, null);
    }
    public static EchoAutomation disable(Stage phase) {
        return new EchoAutomation(null, null, stageName(phase), null);
    }
    public static EchoAutomation disable(ActionType value, Stage phase) {
        return pair(null, value, phase);
    }
    public static EchoAutomation disable(Schema.SObjectType token, ActionType value) {
        return new EchoAutomation(objectName(token), typeName(value), null, null);
    }
    public static EchoAutomation disable(Schema.SObjectType token, Stage phase) {
        return new EchoAutomation(objectName(token), null, stageName(phase), null);
    }
    public static EchoAutomation disable(Schema.SObjectType token, ActionType value, Stage phase) {
        return pair(objectName(token), value, phase);
    }
    public static EchoAutomation disableAction(String developerName) {
        if (String.isBlank(developerName)) throw new BypassException('Action name is required');
        EchoAction__mdt item = EchoAction__mdt.getInstance(developerName);
        if (item == null || !item.Active__c || !item.DeveloperName.equals(developerName))
            throw new BypassException('Expected an active registration by developer name');
        return new EchoAutomation(item.ObjectName__c, item.ActionType__c, item.Stage__c, developerName);
    }

    public void close() {
        if (top !== this || actor != UserInfo.getUserId())
            throw new BypassException('Close each scope once, innermost first, as its opening user');
        top = parent;
        parent = null;
    }

    // Only the engine consumes this predicate. Check both axes to protect validations.
    public static Boolean isDisabled(EchoAction__mdt item) {
        if (top == null || item == null) return false;
        Id userId = UserInfo.getUserId();
        Boolean rule = item.Stage__c == 'VALIDATION' || item.ActionType__c == 'VALIDATION';
        EchoAutomation scope = top;
        while (scope != null) {
            if (scope.actor == userId && scope.validation == rule &&
                (scope.api == null || scope.api == item.ObjectName__c) &&
                (scope.kind == null || scope.kind == item.ActionType__c) &&
                (scope.phase == null || scope.phase == item.Stage__c) &&
                (scope.actionName == null || scope.actionName.equals(item.DeveloperName))) return true;
            scope = scope.parent;
        }
        return false;
    }
}
