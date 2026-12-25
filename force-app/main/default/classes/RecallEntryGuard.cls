/**
 * SCRUM-564 Product Recall AC15: who may record a contact/resolution entry
 * for which customer.
 *
 * FLS cannot express "only own customers" (the design says so explicitly),
 * so the rule runs here as an Apex guard on insert:
 *   - SCRUM564_QM_Manage or SCRUM564_QM_Head  -> any customer
 *   - SCRUM564_Service_Entry                  -> any customer
 *   - SCRUM564_Sales_Entry                    -> account owner only, or the
 *     user is the ACTIVE deputy of the owner (Absence__c, winner per owner =
 *     latest End__c still open, ties to the later Id as String - resolution
 *     logic like AbsenceSyncHandler.consider, read-only)
 *   - holds none of these                     -> refused
 *
 * PermissionSetAssignment is queryable for the running user's OWN assignments
 * (house finding, CommissionApprovalController.holdsPermissionSet); a user
 * without the set simply gets no row.
 *
 * Absence__c is org-only metadata (exists in Test-Org and Prod-Org, not in
 * the repo) - read here, never re-deployed.
 *
 * @author developer-agent
 * @date 2026-12-25
 */
public without sharing class RecallEntryGuard {

    public static final String PS_QM_MANAGE = 'SCRUM564_QM_Manage';
    public static final String PS_QM_HEAD = 'SCRUM564_QM_Head';
    public static final String PS_SALES_ENTRY = 'SCRUM564_Sales_Entry';
    public static final String PS_SERVICE_ENTRY = 'SCRUM564_Service_Entry';

    private static final List<String> ROLE_NAMES = new List<String>{
        PS_QM_MANAGE, PS_QM_HEAD, PS_SALES_ENTRY, PS_SERVICE_ENTRY
    };

    /** Permission sets that identify the acting role (one PSA query per batch). */
    public static Set<String> actingRoles() {
        Set<String> roles = new Set<String>();
        for (PermissionSetAssignment p : [
            SELECT PermissionSet.Name
            FROM PermissionSetAssignment
            WHERE AssigneeId = :UserInfo.getUserId()
              AND PermissionSet.Name IN :ROLE_NAMES
        ]) {
            roles.add(p.PermissionSet.Name);
        }
        return roles;
    }

    public static Boolean isQuality(Set<String> roles) {
        return roles.contains(PS_QM_MANAGE) || roles.contains(PS_QM_HEAD);
    }

    public static Boolean isService(Set<String> roles) {
        return roles.contains(PS_SERVICE_ENTRY);
    }

    public static Boolean isSales(Set<String> roles) {
        return roles.contains(PS_SALES_ENTRY);
    }

    /**
     * May the running user record an entry for the given accounts?
     * Mutates nothing; returns the account Ids that must be refused.
     */
    public static Set<Id> refusedAccounts(Set<Id> accountIds) {
        Set<Id> refused = new Set<Id>();
        if (accountIds == null || accountIds.isEmpty()) {
            return refused;
        }
        Set<String> roles = actingRoles();
        if (isQuality(roles) || isService(roles)) {
            return refused; // any customer
        }
        if (!isSales(roles)) {
            // No entry permission set at all -> nothing may be recorded.
            refused.addAll(accountIds);
            return refused;
        }
        // Sales: own customers, plus customers whose owner has this user as
        // active deputy (absence window open, winner per owner).
        Map<Id, Id> ownerByAccount = new Map<Id, Id>();
        for (Account a : [SELECT Id, OwnerId FROM Account WHERE Id IN :accountIds]) {
            ownerByAccount.put(a.Id, a.OwnerId);
        }
        Set<Id> ownerIds = new Set<Id>(ownerByAccount.values());
        // Winner per owner: latest End__c that has not ended yet; ties to the
        // later Id as String (Id has no relational operator in Apex) -
        // house logic AbsenceSyncHandler.consider.
        Map<Id, Date> endByOwner = new Map<Id, Date>();
        Map<Id, Id> winnerRecByOwner = new Map<Id, Id>();
        Map<Id, Id> deputyByOwner = new Map<Id, Id>();
        for (Absence__c abs : [
            SELECT Absent_User__c, Deputy__c, End__c
            FROM Absence__c
            WHERE Absent_User__c IN :ownerIds AND End__c >= :Date.today()
        ]) {
            Id owner = abs.Absent_User__c;
            Id previous = winnerRecByOwner.get(owner);
            if (previous == null
                || abs.End__c > endByOwner.get(owner)
                || (abs.End__c == endByOwner.get(owner)
                    && String.valueOf(abs.Id) > String.valueOf(previous))) {
                winnerRecByOwner.put(owner, abs.Id);
                endByOwner.put(owner, abs.End__c);
                deputyByOwner.put(owner, abs.Deputy__c);
            }
        }
        Id me = UserInfo.getUserId();
        for (Id acc : accountIds) {
            Id owner = ownerByAccount.get(acc);
            if (owner == me) {
                continue;
            }
            if (deputyByOwner.get(owner) != me) {
                refused.add(acc);
            }
        }
        return refused;
    }
}
