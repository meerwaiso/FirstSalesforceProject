/**
 * SCRUM-587 Customer returns: the service-manager rule (AC5, AC6).
 *
 * "Refund or replacement on a late return, or on damage from the customer's
 * own fault: service manager only. Rejection: any service employee."
 *
 * This is NOT an FLS question — FLS cannot express "only when late/fault" —
 * it is a rule about the acting user, enforced here via a PSA query
 * (house pattern DiscountApprovalService / SCRUM-564 approval guard).
 * Role discriminator: permission set SCRUM587_Serviceleitung (ADR-6).
 *
 * @author developer-agent
 * @date 2027-01-01
 */
public with sharing class DeviceReturnApprovalGuard {

    public static final String PS_SERVICELEITUNG = 'SCRUM587_Serviceleitung';

    /** True when the given user holds the service-management permission set. */
    public static Boolean isServiceleitung(Id userId) {
        if (userId == null) {
            return false;
        }
        for (PermissionSetAssignment p : [
            SELECT Id
            FROM PermissionSetAssignment
            WHERE AssigneeId = :userId
              AND PermissionSet.Name = :PS_SERVICELEITUNG
            LIMIT 1
        ]) {
            return true;
        }
        return false;
    }

    /**
     * Called from the handler when a return moves to Entschieden with
     * Decision Erstattung or Austausch. Throws when the acting user is not
     * a service manager and the return is late or customer-fault.
     */
    public static void assertManagerOnly(Device_Return__c record, Boolean isLate) {
        if (!isLate && !record.Customer_Fault__c) {
            return; // rejection and normal refund/replacement: any service employee
        }
        if (!isServiceleitung(UserInfo.getUserId())) {
            throw new SecurityException('SCRUM-587: Erstattung oder Austausch '
                + 'ist bei verspäteter Rücksendung oder Kundenverschulden nur '
                + 'durch die Serviceleitung möglich.');
        }
    }
}