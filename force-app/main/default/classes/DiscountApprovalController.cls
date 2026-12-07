/**
 * [SCRUM-509] DiscountApprovalController — @AuraEnabled-Endpunkt für die LWC discountApprovalPanel
 * (house pattern CustomerTransferController: statische Methoden, Payload als Map).
 *
 * load(requestId): AC7 — Approver sieht Chance, angeforderter Rabatt, Grund des Reps,
 * die Ansicht ohne Rabatt (Amount / (1 - Discount/100)) und die append-only Historie.
 * decide(requestId, approve, comment): Entscheidung + Kommentar über den Service
 * (Guards: Pending, aktueller Approver, keine Selbstfreigabe — AC5).
 *
 * without sharing mit explizitem Sichtbarkeits-Guard (Owner, Requester, aktueller/letzter
 * Approver oder viewAllRecords-PS Finance/SalesOps): die Sharing-Shares des Designs tragen
 * die Record-Sicht, der Guard verhindert das Erraten fremder Request-Ids.
 */
public without sharing class DiscountApprovalController {

    @AuraEnabled
    public static Map<String, Object> load(Id requestId) {
        // RB-3 (Architect PR #239): ohne viewAll liefert unsichtbare Antraege 0 Zeilen —
        // einfache Zuweisung werfuerfe dann 'List has no rows' statt der Fach-Exception.
        List<Discount_Request__c> rs = [SELECT Id, OwnerId, Name, Opportunity__c, Requested_Discount_Pct__c,
                                        Reason__c, Status__c, Current_Level__c, Current_Approver__c,
                                        Requested_By__c, Opportunity_Amount_Snapshot__c,
                                        Line_Item_Count_Snapshot__c, Decision_Comment__c, Decision_By__c,
                                        Decision_Date__c, Reminded__c, Reminded_On__c, CreatedDate
                                 FROM Discount_Request__c WHERE Id = :requestId LIMIT 1];
        if (rs.isEmpty()) {
            throw new DiscountApprovalService.DiscountApprovalException('This request is not visible to you.');
        }
        Discount_Request__c r = rs[0];
        guardVisible(r);
        // Discount_Reason__c bleibt draussen: die LWC discountApprovalPanel rendert es
        // nicht (gemessen: grep leer), und der Rep-Kontext las das Feld waehrend des
        // Tests nicht (No such column = FLS-Meldung). Payload nur mit gerenderten Feldern.
        Opportunity o = [SELECT Id, Name, Amount, StageName, Discount_in_Pct__c, OwnerId
                         FROM Opportunity WHERE Id = :r.Opportunity__c LIMIT 1];
        List<Discount_Approval_Entry__c> entries = [
            SELECT Id, Action__c, Actor__c, Level__c, Comment__c, CreatedDate,
                   Discount_Pct_Snapshot__c, Opportunity_Amount_Snapshot__c
            FROM Discount_Approval_Entry__c
            WHERE Request__c = :r.Id ORDER BY CreatedDate
        ];
        Map<String, Object> out = new Map<String, Object>();
        out.put('request', r);
        out.put('opportunity', o);
        out.put('entries', entries);
        Set<Id> userIds = new Set<Id>();
        for (Discount_Approval_Entry__c e : entries) { if (e.Actor__c != null) { userIds.add(e.Actor__c); } }
        if (r.Current_Approver__c != null) { userIds.add(r.Current_Approver__c); }
        if (r.Requested_By__c != null) { userIds.add(r.Requested_By__c); }
        if (r.Decision_By__c != null) { userIds.add(r.Decision_By__c); }
        Map<Id, String> names = new Map<Id, String>();
        if (!userIds.isEmpty()) {
            List<Id> userList = new List<Id>(userIds); // SCRUM-488
        for (User u : [SELECT Id, Name FROM User WHERE Id IN :userList]) { names.put(u.Id, u.Name); }
        }
        out.put('names', names);
        out.put('canDecide', r.Status__c == 'Pending'
            && r.Current_Approver__c != null && r.Current_Approver__c == UserInfo.getUserId()
            && r.Current_Approver__c != r.Requested_By__c);
        Decimal d = (o.Discount_in_Pct__c == null) ? 0 : o.Discount_in_Pct__c;
        out.put('withoutDiscountAmount', (o.Amount == null || d >= 100) ? null : o.Amount / (1 - d / 100));
        return out;
    }

    @AuraEnabled
    public static void decide(Id requestId, Boolean approve, String comment) {
        DiscountApprovalService.decide(requestId, approve, comment);
    }

    private static void guardVisible(Discount_Request__c r) {
        Id me = UserInfo.getUserId();
        if (r.OwnerId == me || r.Requested_By__c == me || r.Current_Approver__c == me
            || r.Decision_By__c == me) {
            return;
        }
        List<PermissionSet> ps = [SELECT Id FROM PermissionSet WHERE Name IN (
            'SCRUM509_DiscountApproval_Finance', 'SCRUM509_DiscountApproval_SalesOps')];
        if (!ps.isEmpty()) {
            Set<Id> psIds = new Map<Id, PermissionSet>(ps).keySet();
            List<Id> psIdList = new List<Id>(psIds); // SCRUM-488
            for (PermissionSetAssignment psa : [SELECT Id FROM PermissionSetAssignment
                                                WHERE AssigneeId = :me AND PermissionSetId IN :psIdList LIMIT 1]) {
                return;
            }
        }
        throw new DiscountApprovalService.DiscountApprovalException('This request is not visible to you.');
    }
}