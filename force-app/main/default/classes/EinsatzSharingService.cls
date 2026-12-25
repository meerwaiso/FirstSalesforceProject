/**
 * SCRUM-565: Sharing-Sync fuer Einsatz__c (Vertriebssicht, D8).
 *
 * House-Pattern ReferenzanfrageService (SCRUM-555/509, verifiziert):
 *  - buildShare/insertShares mit RowCause.Manual +
 *    Database.insert(..., false, System.AccessLevel.SYSTEM_MODE) -
 *    Mechanismus-Schreibpfad unabhaengig vom Object-Recht des Agierenden;
 *    allOrNone=false laesst Duplikate einzeln durch.
 *  - je Einsatz ein Read-Share auf den Account-Owner (Haus-Shape
 *    ReferenzanfrageService: "Kontoinhaber"). AccountTeamMember ist in
 *    dieser Org NICHT supportet — gemessen 25.12.2026:
 *    "sObject type 'AccountTeamMember' is not supported" (sf data query).
 *    Techniker-Zugriff laeuft ueber Owner-Zugriff (kein Share noetig).
 *
 * `without sharing`: der Sync muss fremde Accounts lesen
 * (Quirks-Skill 564: mit sharing -> "Zeile nicht sichtbar" wird still zur
 * falschen Entscheidung). FLS bleibt relevant fuer die Share-Felder -
 * ParentId/UserOrGroupId/AccessLevel/RowCause sind Standard-Felder ohne
 * PS-Pflicht.
 */
public without sharing class EinsatzSharingService {

    /**
     * Sync je Einsatz: Read-Share auf den Account-Owner.
     * Bulk: 1 SOQL pro Event (Accounts), kein DML im Loop.
     * Idempotent genug: Duplikate scheitern einzeln (allOrNone=false).
     */
    public static void syncShares(List<Einsatz__c> einsaetze) {
        if (einsaetze == null || einsaetze.isEmpty()) { return; }

        Set<Id> kundeIds = new Set<Id>();
        for (Einsatz__c e : einsaetze) {
            if (e.Kunde__c != null) { kundeIds.add(e.Kunde__c); }
        }
        if (kundeIds.isEmpty()) { return; }

        // SOQL: Account-Owner je Kunde.
        Map<Id, Id> ownerByKunde = new Map<Id, Id>();
        for (Account a : [SELECT Id, OwnerId FROM Account WHERE Id IN :kundeIds]) {
            ownerByKunde.put(a.Id, a.OwnerId);
        }

        List<Einsatz__Share> shares = new List<Einsatz__Share>();
        for (Einsatz__c e : einsaetze) {
            if (e.Kunde__c == null || e.Id == null) { continue; }
            Set<Id> ziel = new Set<Id>();
            Id owner = ownerByKunde.get(e.Kunde__c);
            if (owner != null) { ziel.add(owner); }
            // Owner des Einsatzes + zugewiesener Techniker haben bereits
            // Zugriff (Owner-Zugriff) - keine Shares noetig.
            ziel.remove(e.OwnerId);
            if (e.Techniker__c != null) { ziel.remove(e.Techniker__c); }
            for (Id userId : ziel) {
                shares.add(buildShare(e.Id, userId));
            }
        }
        insertShares(shares);
    }

    public static Einsatz__Share buildShare(Id parentId, Id userId) {
        Einsatz__Share s = new Einsatz__Share();
        s.ParentId = parentId;
        s.UserOrGroupId = userId;
        s.AccessLevel = 'Read';
        s.RowCause = Schema.Einsatz__Share.RowCause.Manual;
        return s;
    }

    public static void insertShares(List<Einsatz__Share> shares) {
        if (shares == null || shares.isEmpty()) { return; }
        Database.insert(shares, false, System.AccessLevel.SYSTEM_MODE);
    }
}
