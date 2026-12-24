// The editor supplies a preference. Only the running user's grants authorize it.
public with sharing class EchoActionAccess {
    public static final String USER_MODE = 'UserMode';
    public static final String SYSTEM_WITH_SHARING = 'SystemModeWithSharing';
    public static final String SYSTEM_WITHOUT_SHARING = 'SystemModeWithoutSharing';

    public static String normalize(String requested) {
        if (String.isBlank(requested) || USER_MODE.equals(requested)) return USER_MODE;
        if (SYSTEM_WITH_SHARING.equals(requested) || SYSTEM_WITHOUT_SHARING.equals(requested)) return requested;
        throw new EchoEngine.ConfigurationException('Invalid Echo execution context.');
    }

    public static String resolve(String requested) {
        String mode = normalize(requested);
        if (mode == USER_MODE) return mode;
        String grantName = mode == SYSTEM_WITH_SHARING
            ? 'Echo_System_With_Sharing' : 'Echo_System_Without_Sharing';
        if (!FeatureManagement.checkPermission(grantName)) {
            throw new EchoEngine.ConfigurationException('Missing Echo permission ' + grantName);
        }
        return mode;
    }
}
