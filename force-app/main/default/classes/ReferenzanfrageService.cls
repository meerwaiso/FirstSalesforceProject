/**
 * [SCRUM-555] ReferenzanfrageService — Guards G1–G6, Quartalsarithmetik,
 * Teamleitungs-Aufloesung (ADR-3), Share-Builder, Notify-Queueable, Werktage.
 * public without sharing (Haus 449/505): Mechanik-Pfade laufen im FLS-Modus des
 * agierenden Users; Mechanismus-Schreibpfade explizit SYSTEM_MODE (Haus 509 RB-4:
 * API-67-User-Mode-Default; anon verweigert SYSTEM_MODE, gemessen 2026-12-06).
 * sharingModel des Objekts bleibt Private — Sichtbarkeit ueber Shares (ADR-5).
 */
public without sharing class ReferenzanfrageService {

    public static final Integer QUARTER_LIMIT = 2;              // AC7
    public static final Integer ESCALATION_WORKING_DAYS = 3;    // AC6
    public static final Integer CONSENT_VALIDITY_DAYS = 365;    // AC1: 12 Monate
    public static final String TL_PS_NAME = 'SCRUM555_Teamleitung';

    // @testVisible-Zaehler (Haus 445/509) — Tests zaehlen ohne Async-Warten
    @testVisible private static Integer notifyEnqueueCount = 0;
    @testVisible private static Integer mappingSoqlCount = 0;

    /** Kontext-Flag: Mechanismus-Schreibpfade (Trigger-Handler, Batches) setzen
     *  dieses Flag, damit AccountReferenzTrigger Systemfelder nicht als
     *  User-Edit blockt (Anker-Liste bleibt scharf fuer echte User-Edits). */
    @testVisible private static Boolean systemWriteActive = false;

    public static Boolean isSystemWriteActive() { return systemWriteActive; }
    public static void beginSystemWrite() { systemWriteActive = true; }
    public static void endSystemWrite() { systemWriteActive = false; }

    public class ReferenzanfrageException extends Exception {}

    // ---------------------------------------------------------------- Quartals-Schluessel

    /** Lazyer Quartals-Schluessel YYYY-Qn (Haus-Pattern CommissionConfigKeyHandler). */
    public static String quarterKey(Date d) {
        Date ref = (d == null) ? Date.today() : d;
        return String.valueOf(ref.year()) + '-Q' + quarterNumber(ref);
    }

    public static Integer quarterNumber(Date d) {
        Integer m = (d == null ? Date.today() : d).month();
        return ((m - 1) / 3) + 1;
    }

    // ---------------------------------------------------------------- Werktage (ADR-9)

    /** Volle Werktage zwischen Start und heute (Mo-Fr; kein Feiertagskalender, O-1).
     *  KOPIE aus DiscountApprovalService.cls:432 (SCRUM-509) — ADR-9: Copy statt
     *  Cross-Ticket-Import (Entkopplung). */
    public static Integer workingDaysSince(DateTime start) {
        if (start == null) { return 0; }
        Date cur = start.date();
        Date to = Date.today();
        Integer n = 0;
        while (cur < to) {
            cur = cur.addDays(1);
            if (!isWeekend(cur)) { n++; }
        }
        return n;
    }

    /** Wochenend-Erkennung ohne platform-dayOfWeek (Zeller-Kongruenz) — KOPIE
     *  DiscountApprovalService.cls:446 (SCRUM-509). */
    public static Boolean isWeekend(Date d) {
        Integer y = d.year();
        Integer m = d.month();
        Integer q = d.day();
        if (m < 3) { m += 12; y -= 1; }
        Integer K = math.mod(y, 100);
        Integer J = y / 100;
        Integer h = math.mod(q + (13 * (m + 1)) / 5 + K + K / 4 + J / 4 + 5 * J, 7);
        return h == 0 || h == 1;
    }

    // ---------------------------------------------------------------- Guards G1–G6 (before insert)

    /** Sammel-Pruefung G1–G6 ueber alle neuen Anfragen (eine SOQL je sObject-Typ).
     *  Rueckgabe: Fehlermeldung je_listenindex oder null — index-based, weil
     *  vor Insert keine Id existiert und zwei Anfragen je Account denselben
     *  Account Schluessel haetten. */
    public static Map<Integer, String> validateInsert(List<Referenzanfrage__c> newRequests) {
        Map<Integer, String> errors = new Map<Integer, String>();
        if (newRequests == null || newRequests.isEmpty()) { return errors; }

        Set<Id> accountIds = new Set<Id>();
        for (Referenzanfrage__c r : newRequests) {
            if (r.Account__c != null) { accountIds.add(r.Account__c); }
        }
        Map<Id, Account> accounts = new Map<Id, Account>(
            [SELECT Id, Ist_Referenzkunde__c, Zustimmung_Gueltig_Bis__c, Widerruf_Am__c,
                    Referenz_Nutzungsschluessel__c, Referenz_Nutzungen_Quartal__c
             FROM Account WHERE Id IN :accountIds]);

        // G5: eine Aggregate-SOQL je Kandidaten-Account (ADR-4: offener High-Case)
        Map<Id, Integer> openHighCases = new Map<Id, Integer>();
        for (AggregateResult ar : [SELECT AccountId, COUNT(Id) caseCount FROM Case
                                   WHERE AccountId IN :accountIds
                                     AND Priority = 'High' AND IsClosed = false
                                   GROUP BY AccountId]) {
            openHighCases.put((Id) ar.get('AccountId'), (Integer) ar.get('caseCount'));
        }

        // G6: bestehende OFFENE Anfragen je Account (Anti-Spam, ADR-7)
        Set<Id> openAccountIds = new Set<Id>();
        for (Referenzanfrage__c existing : [SELECT Account__c FROM Referenzanfrage__c
                                            WHERE Account__c IN :accountIds
                                              AND Status__c = 'Offen']) {
            openAccountIds.add(existing.Account__c);
        }

        String currentKey = quarterKey(Date.today());
        // Duplikate innerhalb des Inserts selbst merken (zwei neue Anfragen fuer
        // denselben Account im selben Kontext)
        Set<Id> intraInsertAccounts = new Set<Id>();

        for (Integer i = 0; i < newRequests.size(); i++) {
            Referenzanfrage__c r = newRequests[i];
            Account a = accounts.get(r.Account__c);
            if (a == null) {
                errors.put(i, 'Account nicht gefunden: ' + r.Account__c);
                continue;
            }
            // G1
            if (!a.Ist_Referenzkunde__c) {
                errors.put(i, 'Kunde ist nicht als Referenzkunde markiert.');
                continue;
            }
            // G2 (AC2: abgelaufen → nicht anfragbar bis Erneuerung)
            if (a.Zustimmung_Gueltig_Bis__c == null || a.Zustimmung_Gueltig_Bis__c < Date.today()) {
                errors.put(i, 'Zustimmung ist abgelaufen — Kontoinhaber muss sie erneuern.');
                continue;
            }
            // G3 (AC3: Widerruf sperrt sofort, Query-Zeit-Guard)
            if (a.Widerruf_Am__c != null) {
                errors.put(i, 'Kunde hat die Referenzzustimmung widerrufen.');
                continue;
            }
            // G4 (AC7: max. 2 erfasste Gespraech je Quartal; Schluessel-Mismatch → 0)
            Integer used = (a.Referenz_Nutzungsschluessel__c == currentKey)
                    ? (a.Referenz_Nutzungen_Quartal__c == null ? 0 : a.Referenz_Nutzungen_Quartal__c.intValue())
                    : 0;
            if (used >= QUARTER_LIMIT) {
                errors.put(i, 'Quartalslimit erreicht: maximal ' + QUARTER_LIMIT
                    + ' Referenzgespraechje je Quartal.');
                continue;
            }
            // G5 (AC8: offene dringende Beschwerde = offener High-Case, ADR-4)
            if (openHighCases.containsKey(a.Id)) {
                errors.put(i, 'Kunde hat eine offene dringende Beschwerde (High-Priority-Case).');
                continue;
            }
            // G6 (ADR-7: keine weitere OFFENE Anfrage je Account)
            if (openAccountIds.contains(a.Id) || intraInsertAccounts.contains(a.Id)) {
                errors.put(i, 'Es gibt bereits eine offene Anfrage fuer diesen Kunden.');
                continue;
            }
            intraInsertAccounts.add(a.Id);
        }
        return errors;
    }

    /** Offene High-Cases je Account (eine Aggregate-SOQL) — fuer Controller-G5
     *  und die Kontaktdaten-Warnung (AC8). */
    public static Map<Id, Integer> openHighCaseCount(Set<Id> accountIds) {
        Map<Id, Integer> out = new Map<Id, Integer>();
        if (accountIds == null || accountIds.isEmpty()) { return out; }
        for (AggregateResult ar : [SELECT AccountId, COUNT(Id) caseCount FROM Case
                                   WHERE AccountId IN :accountIds
                                     AND Priority = 'High' AND IsClosed = false
                                   GROUP BY AccountId]) {
            out.put((Id) ar.get('AccountId'), (Integer) ar.get('caseCount'));
        }
        return out;
    }

    // ---------------------------------------------------------------- createRequest / decide

    /** Legt eine Anfrage an. Guards G1–G6; Fehler als lesbare Meldung
     *  (ReferenzanfrageException mit G-Text fuer den LWC-Panel-Kontext). */
    public static Referenzanfrage__c createRequest(Id accountId, Id opportunityId) {
        Referenzanfrage__c r = new Referenzanfrage__c(
            Account__c = accountId, Opportunity__c = opportunityId);
        Map<Integer, String> errors = validateInsert(new List<Referenzanfrage__c>{ r });
        if (errors.containsKey(0)) {
            throw new ReferenzanfrageException(errors.get(0));
        }
        insert r;   // Trigger: after-insert Share + Account-Writeback + Notify
        // SCRUM-559: AutoNumber wird nach dem Insert NICHT in das In-Memory-Objekt
        // zurueckgeschrieben (gemessen: r.Name == null; Re-Query liefert den Wert) —
        // der Controller haengt r.Name in die Erfolgs-Meldung ('Anfrage null ...').
        // Name-Felder sind moreover nicht writeable (gemessen: "Field is not
        // writeable: Referenzanfrage__c.Name"), also das vollstaendig re-gequeryte
        // Record zurueckgeben (+1 SOQL je Anfrage, Volumen gering).
        return [SELECT Id, Name, Account__c, Opportunity__c, Status__c, CreatedDate
                FROM Referenzanfrage__c WHERE Id = :r.Id LIMIT 1];
    }

    /** Entscheidung des Kontoinhabers. Enforcement liegt im Trigger
     *  (Owner-Guard + Begruendungspflicht); hier nur SYSTEM_MODE-Update
     *  (Haus 509 RB-4) — der Trigger-Guard prueft UserInfo.getUserId() unabhaengig. */
    public static void decide(Id requestId, Boolean approved, String comment) {
        Referenzanfrage__c r = [SELECT Id, Status__c FROM Referenzanfrage__c WHERE Id = :requestId LIMIT 1];
        if (r.Status__c != 'Offen') {
            throw new ReferenzanfrageException('Anfrage ist bereits entschieden (' + r.Status__c + ').');
        }
        r.Status__c = approved ? 'Zugesagt' : 'Abgelehnt';
        r.Entscheidung_Begruendung__c = comment;
        Database.update(new List<Referenzanfrage__c>{ r }, true, System.AccessLevel.SYSTEM_MODE);
    }

    // ---------------------------------------------------------------- Teamleitung (ADR-3)

    /** Aufloesungskette: (1) DiscountApprovalManager__c-Mapping fuer den
     *  Kontoinhaber; (2) Fallback Owner.ManagerId; (3) null → Caller mailt den
     *  anfragenden Rep mit Hinweis (kein stiller Skip, O-4).
     *  Rollen-Hierarchie ungenutzbar (alle 11 User ohne Rolle — gemessen 445/509/555). */
    public static Map<Id, Id> resolveTeamLeads(Set<Id> ownerIds) {
        Map<Id, Id> out = new Map<Id, Id>();
        if (ownerIds == null || ownerIds.isEmpty()) { return out; }
        mappingSoqlCount++;
        Map<Id, Id> mapped = new Map<Id, Id>();
        for (DiscountApprovalManager__c m : [SELECT Rep__c, Manager__c
                                             FROM DiscountApprovalManager__c
                                             WHERE Rep__c IN :ownerIds]) {
            if (m.Rep__c != null && m.Manager__c != null) { mapped.put(m.Rep__c, m.Manager__c); }
        }
        // Fallback: ManagerId der Kontoinhaber
        Set<Id> unmapped = new Set<Id>();
        for (Id ownerId : ownerIds) {
            if (mapped.containsKey(ownerId)) { out.put(ownerId, mapped.get(ownerId)); }
            else { unmapped.add(ownerId); }
        }
        if (!unmapped.isEmpty()) {
            List<Id> unmappedList = new List<Id>(unmapped); // SCRUM-488: IN :Set wirft tmpVar1
            for (User u : [SELECT Id, ManagerId FROM User WHERE Id IN :unmappedList]) {
                if (u.ManagerId != null) { out.put(u.Id, u.ManagerId); }
            }
        }
        return out;
    }

    /** Halter der Teamleitungs-PS (Account-Trigger-Guard: Nicht-Owner-Delta auf
     *  Referenz-Felder ist fuer TL-PS-Inhaber erlaubt). Eine gecachte SOQL. */
    private static Set<Id> tlPsHolderCache;
    public static Set<Id> teamLeadHolders() {
        if (tlPsHolderCache != null) { return tlPsHolderCache; }
        tlPsHolderCache = new Set<Id>();
        List<PermissionSet> ps = [SELECT Id FROM PermissionSet
                                  WHERE Name = :TL_PS_NAME LIMIT 1];
        if (ps.isEmpty()) { return tlPsHolderCache; }
        for (PermissionSetAssignment psa : [SELECT AssigneeId FROM PermissionSetAssignment
                                            WHERE PermissionSetId = :ps[0].Id]) {
            tlPsHolderCache.add(psa.AssigneeId);
        }
        return tlPsHolderCache;
    }

    // ---------------------------------------------------------------- Shares (ADR-5, Haus 509)

    public static Referenzanfrage__Share buildShare(Referenzanfrage__c r, Id userId, String access) {
        Referenzanfrage__Share s = new Referenzanfrage__Share();
        s.ParentId = r.Id;
        s.UserOrGroupId = userId;
        s.AccessLevel = access;
        s.RowCause = Schema.Referenzanfrage__Share.RowCause.Manual;
        return s;
    }

    /** Share-Insert in ALLEN Schreibpfaden (Probe-Punkt, Haus 505: DML laeuft im
     *  FLS-Modus des agierenden Users). SYSTEM_MODE wie Haus 509 RB-3/RB-4:
     *  Mechanismus-Schreibpfad unabhaengig vom Object-Recht des Agierenden;
     *  allOrNone=false laesst Duplikate einzeln durch. */
    public static void insertShares(List<Referenzanfrage__Share> shares) {
        if (shares == null || shares.isEmpty()) { return; }
        Database.insert(shares, false, System.AccessLevel.SYSTEM_MODE);
    }

    // ---------------------------------------------------------------- Notify (ADR-8)

    /** Mail-Payload je Empfaenger — Build im aufrufenden Kontext, Versand im
     *  Queueable (Haus 447: Payload im Job, keine SOQL im Job). */
    public class MailPayload {
        @testVisible public Id userId;
        @testVisible public String subject;
        @testVisible public String body;
        public MailPayload(Id userId, String subject, String body) {
            this.userId = userId; this.subject = subject; this.body = body;
        }
    }

    /** Eine enqueueJob pro Aufruf-Kontext (Haus 445/509). */
    public static void notifyUsers(List<MailPayload> payloads) {
        if (payloads == null || payloads.isEmpty()) { return; }
        System.enqueueJob(new ReferenzanfrageNotify(payloads));
        notifyEnqueueCount++;
    }

    public static String orgUrl() {
        String orgUrl = URL.getOrgDomainUrl().toExternalForm();
        if (orgUrl.endsWith('/')) { orgUrl = orgUrl.substring(0, orgUrl.length() - 1); }
        return orgUrl;
    }

    /** Bullet-Zeile fuer eine Anfrage: Kunde, Chance, Link (Haus-Shape noticeLine). */
    public static String noticeLine(Referenzanfrage__c r, Account a, Opportunity o) {
        String line = (a != null ? a.Name : r.Account__c) + ' — '
            + (o != null ? o.Name : r.Opportunity__c);
        if (r.Id != null) { line += ' — ' + orgUrl() + '/' + r.Id; }
        return line;
    }
}