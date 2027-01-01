/**
 * SCRUM-587 Customer returns: sharing sync for the sales view (ADR-7).
 *
 * House pattern EinsatzSharingService (SCRUM-565/555/509, verified):
 *  - buildShare/insertShares with RowCause.Manual +
 *    Database.insert(..., false, System.AccessLevel.SYSTEM_MODE) — the
 *    mechanism path is independent of the actor's object rights;
 *    allOrNone=false lets single duplicates pass.
 *  - One read share per return on the ACCOUNT OWNER (PO-confirmed reading
 *    O-3: "their customers" = accounts the sales user owns; account teams
 *    are not supported in this org). The record owner needs no share.
 *
 * `without sharing`: the sync must read foreign accounts (house 564/565).
 * FLS stays relevant for the share fields — ParentId/UserOrGroupId/
 * AccessLevel/RowCause are standard fields without PS obligation.
 */
public without sharing class DeviceReturnSharingService {

    /**
     * Sync per return: read share on the account owner.
     * Bulk: 1 SOQL per event (accounts), no DML in the loop.
     * Idempotent enough: duplicates fail individually (allOrNone=false).
     */
    public static void syncShares(List<Device_Return__c> returns) {
        if (returns == null || returns.isEmpty()) { return; }

        Set<Id> accountIds = new Set<Id>();
        for (Device_Return__c r : returns) {
            if (r.Account__c != null) { accountIds.add(r.Account__c); }
        }
        if (accountIds.isEmpty()) { return; }

        // SOQL: account owner per customer.
        Map<Id, Id> ownerByAccount = new Map<Id, Id>();
        for (Account a : [SELECT Id, OwnerId FROM Account WHERE Id IN :accountIds]) {
            ownerByAccount.put(a.Id, a.OwnerId);
        }

        List<Device_Return__Share> shares = new List<Device_Return__Share>();
        for (Device_Return__c r : returns) {
            if (r.Account__c == null || r.Id == null) { continue; }
            Set<Id> target = new Set<Id>();
            Id owner = ownerByAccount.get(r.Account__c);
            if (owner != null) { target.add(owner); }
            // The return owner already has access (owner access).
            target.remove(r.OwnerId);
            for (Id userId : target) {
                shares.add(buildShare(r.Id, userId));
            }
        }
        insertShares(shares);
    }

    public static Device_Return__Share buildShare(Id parentId, Id userId) {
        Device_Return__Share s = new Device_Return__Share();
        s.ParentId = parentId;
        s.UserOrGroupId = userId;
        s.AccessLevel = 'Read';
        s.RowCause = Schema.Device_Return__Share.RowCause.Manual;
        return s;
    }

    public static void insertShares(List<Device_Return__Share> shares) {
        if (shares == null || shares.isEmpty()) { return; }
        Database.insert(shares, false, System.AccessLevel.SYSTEM_MODE);
    }
}