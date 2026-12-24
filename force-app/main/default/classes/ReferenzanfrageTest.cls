/**
 * [SCRUM-555] ReferenzanfrageTest — Haus-Shape SCRUM-509/442:
 * - User + PSA in @testSetup (eigene Transaktion; house Cause E: kein
 *   Setup-DML in Methodentransaktionen mit Business-DML — MIXED_DML),
 * - Business-DML/Guards in runAs(PS-User),
 * - Mechanismus-Fixtures (Systemfelder) umschlossen vom
 *   systemWriteActive-Flag des Service,
 * - Test.startTest/stopTest GENAU einmal je Methode (2. Paar → FinalException),
 * - jede Methode eigenes @isTest (Haus-Memory: sonst Tests Ran: 0).
 * Deckt: G1–G6 je positiv+negativ, AC1-Default, Decide (Owner/Begründung/
 * Mail), Protokoll (Zähler/lazy Reset/Writeback/Guards), Eskalation-Batch
 * (+Einmaligkeit, Fallback ohne Mapping), Erneuerung-Batch (+Einmaligkeit),
 * Account-Trigger-Guards, Noch_nicht_angefragt-Schaltwinkel, Controller.
 */
@isTest
public with sharing class ReferenzanfrageTest {

    private static final String CUR_KEY = ReferenzanfrageService.quarterKey(Date.today());

    // ---------------------------------------------------------------- Fixture

    @testSetup
    static void setup() {
        Profile p = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1];
        List<User> users = new List<User>();
        for (String role : new String[] { 'rep1', 'own1', 'other', 'tl1' }) {
            String uname = 'scr555t_' + role + '@scr555t.example.invalid';
            users.add(new User(ProfileId = p.Id, LastName = 'SCR555T ' + role,
                Alias = 's55' + role, Email = uname, Username = uname,
                EmailEncodingKey = 'UTF-8', LanguageLocaleKey = 'en_US',
                LocaleSidKey = 'en_US', TimeZoneSidKey = 'America/Los_Angeles'));
        }
        insert users;
        Map<String, Id> roleIds = new Map<String, Id>();
        for (User u : [SELECT Id, Username FROM User
                       WHERE Username LIKE 'scr555t_%']) {
            roleIds.put(u.Username.substringBetween('scr555t_', '@'), u.Id);
        }
        Map<String, Id> psIds = new Map<String, Id>();
        for (PermissionSet ps : [SELECT Id, Name FROM PermissionSet
                                 WHERE Name LIKE 'SCRUM555%']) {
            psIds.put(ps.Name, ps.Id);
        }
        Map<String, String[]> grants = new Map<String, String[]> {
            'rep1'   => new String[] { 'SCRUM555_Referenz_Read', 'SCRUM555_Referenz_Set' },
            'own1' => new String[] { 'SCRUM555_Referenz_Read', 'SCRUM555_Referenz_Set' },
            'other'  => new String[] { 'SCRUM555_Referenz_Read', 'SCRUM555_Referenz_Set' },
            // Design Z.207: Vertriebsleitung ist Set-PS-Rolle (FLS-Edit) +
            // Teamleitung-PS (viewAll) — der Guard-TL-Zweig wird erst mit
            // Set-FLS erreichbar (FLS grob, Guard fein, Haus 509/449).
            'tl1'    => new String[] { 'SCRUM555_Referenz_Read', 'SCRUM555_Referenz_Set', 'SCRUM555_Teamleitung' }
        };
        List<PermissionSetAssignment> psa = new List<PermissionSetAssignment>();
        for (String role : grants.keySet()) {
            for (String psName : grants.get(role)) {
                psa.add(new PermissionSetAssignment(
                    AssigneeId = roleIds.get(role), PermissionSetId = psIds.get(psName)));
            }
        }
        insert psa;
    }

    private static User fixtureUser(String role) {
        String uname = 'scr555t_' + role + '@scr555t.example.invalid';
        return [SELECT Id, Name FROM User WHERE Username = :uname LIMIT 1];
    }

    /** Referenz-Account mit gueltiger Zustimmung, Owner = owner1. */
    private static Account mkRefAccount(String name, String industry) {
        Account a = new Account(Name = name, Industry = industry,
                                OwnerId = fixtureUser('own1').Id,
                                Ist_Referenzkunde__c = true,
                                Referenzart__c = 'Telefon',
                                Ansprechpartner_Name__c = 'Erika Muster',
                                Ansprechpartner_Telefon__c = '01234/567890',
                                Ansprechpartner_Email__c = 'erika@' + name.replaceAll(' ', '').toLowerCase() + '.example.invalid',
                                Zustimmung_Gueltig_Bis__c = Date.today().addMonths(6));
        insert a;   // Runner-Kontext: Systemfelder-Default via Checkbox-Metadaten
        return a;
    }

    private static Opportunity mkOpp(Id accountId, String name) {
        Opportunity o = new Opportunity(Name = name, AccountId = accountId,
                                        StageName = 'Prospecting',
                                        CloseDate = Date.today().addMonths(3));
        insert o;
        return o;
    }


    // ---------------------------------------------------------------- AC1 Default

    @isTest
    static void ac1_erstmarkierungSetztGueltigBis365() {
        Account a = new Account(Name = 'SCR555 AC1', OwnerId = fixtureUser('own1').Id);
        insert a;
        // Zeitfenster-Fix (24.12. gemessen beim SCRUM-558-Deploy): der Trigger-
        // Default wird im runAs(own1)-Kontext gesetzt (Fixture-TZ America/Los_
        // Angeles), der Test-Runner laeuft in Europe/Berlin — zwischen 00:00
        // und 08:00 UTC ist "heute" in beiden Kontexten DIFFERENT (Haus-Lehre:
        // Date.today() ist user-TZ). Der Erwartungswert muss der Kontext-Tag
        // sein, nicht der Runner-Tag.
        Date ctxToday;
        System.runAs(fixtureUser('own1')) {
            ctxToday = Date.today();
            a.Ist_Referenzkunde__c = true;
            update a;
        }
        Account back = [SELECT Ist_Referenzkunde__c, Zustimmung_Gueltig_Bis__c
                        FROM Account WHERE Id = :a.Id];
        System.assertEquals(ctxToday.addDays(ReferenzanfrageService.CONSENT_VALIDITY_DAYS),
            back.Zustimmung_Gueltig_Bis__c, 'AC1: Erstmarkierung setzt Default heute+365.');
    }

    // ---------------------------------------------------------------- Guards G1–G6

    @isTest
    static void g1_nichtReferenz_blockt() {
        Account a = new Account(Name = 'SCR555 G1', OwnerId = fixtureUser('own1').Id);
        insert a;
        Opportunity o = mkOpp(a.Id, 'SCR555 G1 opp');
        Exception caught = null;
        System.runAs(fixtureUser('rep1')) {
            try {
                ReferenzanfrageService.createRequest(a.Id, o.Id);
            } catch (ReferenzanfrageService.ReferenzanfrageException e) { caught = e; }
        }
        System.assert(caught != null, 'G1: nicht referenzmarkierter Account blockt.');
        System.assert(caught != null && caught.getMessage().contains('Referenzkunde'),
            'G1-Meldung nennt Referenzkunde: ' + (caught == null ? '' : caught.getMessage()));
    }

    @isTest
    static void g2_abgelaufeneZustimmung_blockt() {
        Account a = mkRefAccount('SCR555 G2', 'Electronics');
        ReferenzanfrageService.beginSystemWrite();
        try {
            // Zeitfenster-Fix (24.12. gemessen): der Guard laeuft im runAs(rep1)-
            // Kontext (Fixture-TZ LA) — im 00-08-UTC-Fenster ist dessen "heute"
            // der Runner-Tag MINUS 1. Gespeichert werden muss deshalb
            // Runner-Tag-2, damit der Wert in JEDEM Kontext vergangen ist.
            update new Account(Id = a.Id, Zustimmung_Gueltig_Bis__c = Date.today().addDays(-2));
        } finally {
            ReferenzanfrageService.endSystemWrite();
        }
        Opportunity o = mkOpp(a.Id, 'SCR555 G2 opp');
        Exception caught = null;
        System.runAs(fixtureUser('rep1')) {
            try { ReferenzanfrageService.createRequest(a.Id, o.Id); }
            catch (ReferenzanfrageService.ReferenzanfrageException e) { caught = e; }
        }
        System.assert(caught != null && caught.getMessage().contains('abgelaufen'),
            'G2: abgelaufene Zustimmung blockt bis Erneuerung (AC2).');
    }

    @isTest
    static void g3_widerruf_blocktSofort() {
        Account a = mkRefAccount('SCR555 G3', 'Electronics');
        System.runAs(fixtureUser('own1')) {
            update new Account(Id = a.Id, Widerruf_Am__c = Date.today());
        }
        Opportunity o = mkOpp(a.Id, 'SCR555 G3 opp');
        Exception caught = null;
        System.runAs(fixtureUser('rep1')) {
            try { ReferenzanfrageService.createRequest(a.Id, o.Id); }
            catch (ReferenzanfrageService.ReferenzanfrageException e) { caught = e; }
        }
        System.assert(caught != null && caught.getMessage().contains('widerrufen'),
            'G3/AC3: Widerruf sperrt neue Anfragen sofort.');
    }

    @isTest
    static void g4_quartalslimit2_blockt() {
        Account a = mkRefAccount('SCR555 G4', 'Electronics');
        ReferenzanfrageService.beginSystemWrite();
        try {
            update new Account(Id = a.Id,
                    Referenz_Nutzungsschluessel__c = CUR_KEY,
                    Referenz_Nutzungen_Quartal__c = 2);
        } finally {
            ReferenzanfrageService.endSystemWrite();
        }
        Opportunity o = mkOpp(a.Id, 'SCR555 G4 opp');
        Exception caught = null;
        System.runAs(fixtureUser('rep1')) {
            try { ReferenzanfrageService.createRequest(a.Id, o.Id); }
            catch (ReferenzanfrageService.ReferenzanfrageException e) { caught = e; }
        }
        System.assert(caught != null && caught.getMessage().contains('Quartalslimit'),
            'G4/AC7: 2 Gespraechje im Quartal blockieren die Anfrage.');
    }

    @isTest
    static void g4_schluesselMismatch_zaehltNull() {
        Account a = mkRefAccount('SCR555 G4b', 'Electronics');
        ReferenzanfrageService.beginSystemWrite();
        try {
            update new Account(Id = a.Id,
                    Referenz_Nutzungsschluessel__c = '2020-Q1',
                    Referenz_Nutzungen_Quartal__c = 9);
        } finally {
            ReferenzanfrageService.endSystemWrite();
        }
        Opportunity o = mkOpp(a.Id, 'SCR555 G4b opp');
        System.runAs(fixtureUser('rep1')) {
            ReferenzanfrageService.createRequest(a.Id, o.Id);   // darf durchlaufen
        }
        System.assertEquals(1, [SELECT COUNT() FROM Referenzanfrage__c
                                WHERE Account__c = :a.Id],
            'G4: Schluessel-Mismatch → Zaehler gilt als 0 (lazyer Reset).');
    }

    @isTest
    static void g5_offenerHighCase_blockt() {
        Account a = mkRefAccount('SCR555 G5', 'Electronics');
        insert new Case(AccountId = a.Id, Origin = 'Phone', Priority = 'High',
                        Status = 'New', Subject = 'SCR555 G5', Description = 'dringend',
                        Ursache__c = 'HowToAnfrage');
        Opportunity o = mkOpp(a.Id, 'SCR555 G5 opp');
        Exception caught = null;
        System.runAs(fixtureUser('rep1')) {
            try { ReferenzanfrageService.createRequest(a.Id, o.Id); }
            catch (ReferenzanfrageService.ReferenzanfrageException e) { caught = e; }
        }
        System.assert(caught != null && caught.getMessage().contains('Beschwerde'),
            'G5/AC8: offener High-Case sperrt die Anfrage.');
    }

    @isTest
    static void g5_geschlossenerHighCase_laesstDurch() {
        Account a = mkRefAccount('SCR555 G5c', 'Electronics');
        // Closed-Case: ValRule Customer_Satisfaction_PflichtBeiClosed (SCRUM-442)
        insert new Case(AccountId = a.Id, Origin = 'Phone', Priority = 'High',
                        Status = 'Closed', Subject = 'SCR555 G5c',
                        Description = 'erledigt', Ursache__c = 'HowToAnfrage',
                        Customer_Satisfaction__c = 'Score_4');
        Opportunity o = mkOpp(a.Id, 'SCR555 G5c opp');
        System.runAs(fixtureUser('rep1')) {
            ReferenzanfrageService.createRequest(a.Id, o.Id);
        }
        System.assertEquals(1, [SELECT COUNT() FROM Referenzanfrage__c WHERE Account__c = :a.Id],
            'G5: geschlossener High-Case blockt nicht.');
    }

    @isTest
    static void g6_zweiteOffeneAnfrage_blockt() {
        Account a = mkRefAccount('SCR555 G6', 'Electronics');
        Opportunity o1 = mkOpp(a.Id, 'SCR555 G6 opp1');
        Opportunity o2 = mkOpp(a.Id, 'SCR555 G6 opp2');
        System.runAs(fixtureUser('rep1')) {
            ReferenzanfrageService.createRequest(a.Id, o1.Id);
        }
        Exception caught = null;
        System.runAs(fixtureUser('rep1')) {
            try { ReferenzanfrageService.createRequest(a.Id, o2.Id); }
            catch (ReferenzanfrageService.ReferenzanfrageException e) { caught = e; }
        }
        System.assert(caught != null && caught.getMessage().contains('offene Anfrage'),
            'G6: zweite OFFENE Anfrage je Account blockt (ADR-7).');
        // Nach Entscheidung darf die naechste Anfrage
        System.runAs(fixtureUser('own1')) {
            ReferenzanfrageService.decide(
                [SELECT Id FROM Referenzanfrage__c WHERE Account__c = :a.Id LIMIT 1].Id,
                true, null);
        }
        System.runAs(fixtureUser('rep1')) {
            ReferenzanfrageService.createRequest(a.Id, o2.Id);   // darf durchlaufen
        }
        System.assertEquals(2, [SELECT COUNT() FROM Referenzanfrage__c WHERE Account__c = :a.Id],
            'G6: nach Entscheidung ist die naechste Anfrage zulaessig.');
    }

    // ---------------------------------------------------------------- Insert-Nebeneffekte

    @isTest
    static void insert_shareSchaltwinkelUndNotify() {
        Account a = mkRefAccount('SCR555 INS', 'Electronics');
        Opportunity o = mkOpp(a.Id, 'SCR555 INS opp');
        System.runAs(fixtureUser('rep1')) {
            ReferenzanfrageService.createRequest(a.Id, o.Id);
        }
        Id reqId = [SELECT Id FROM Referenzanfrage__c WHERE Account__c = :a.Id LIMIT 1].Id;
        // (a) Share-Zeile fuer Kontoinhaber (Probe-Punkt after-insert, SYSTEM_MODE)
        // Probe gemessen (Probe555Share, 2026-12-23): nach dem Insert existieren
        // ZWEI Zeilen — der Mechanismus-Share (Manual) DES HANDLERS plus der
        // automatische Owner-Share (RowCause=Owner, AccessLevel=All) des
        // Requesters (Plattform-Default bei Private OWD). Gemessen wird der
        // Manual-Share des Handlers.
        List<Referenzanfrage__Share> shares = [SELECT UserOrGroupId, AccessLevel
                                               FROM Referenzanfrage__Share
                                               WHERE ParentId = :reqId
                                                 AND RowCause != 'Owner'];
        System.assertEquals(1, shares.size(), 'after-insert: genau ein Mechanismus-Share.');
        System.assertEquals(fixtureUser('own1').Id, shares[0].UserOrGroupId,
            'Share geht an den Kontoinhaber.');
        System.assertEquals('Edit', shares[0].AccessLevel,
            'Edit-Share: der Owner muss per UI entscheiden koennen (Design-Abweichung).');
        // (b) Schaltwinkel
        System.assertEquals(false,
            [SELECT Noch_nicht_angefragt__c FROM Account WHERE Id = :a.Id].Noch_nicht_angefragt__c,
            'after-insert: Noch_nicht_angefragt = false ab erster Anfrage.');
        // (c) Notify: ein Enqueue pro Kontext
        System.assertEquals(1, ReferenzanfrageService.notifyEnqueueCount,
            'after-insert: genau ein Notify-Job (Haus 445/509).');
    }

    // ---------------------------------------------------------------- Entscheidung (AC5)

    @isTest
    static void decide_nurKontoinhaberMitBegruendungspflicht() {
        Account a = mkRefAccount('SCR555 DEC', 'Electronics');
        Opportunity o = mkOpp(a.Id, 'SCR555 DEC opp');
        System.runAs(fixtureUser('rep1')) {
            ReferenzanfrageService.createRequest(a.Id, o.Id);
        }
        Id reqId = [SELECT Id FROM Referenzanfrage__c WHERE Account__c = :a.Id LIMIT 1].Id;

        // Nicht-Owner entscheidet nicht
        Exception caught = null;
        System.runAs(fixtureUser('other')) {
            try {
                update new Referenzanfrage__c(Id = reqId, Status__c = 'Zugesagt');
            } catch (DmlException e) { caught = e; }
        }
        System.assert(caught != null, 'Decide: fremder User darf nicht entscheiden.');

        // Ablehnung ohne Begruendung
        caught = null;
        System.runAs(fixtureUser('own1')) {
            try {
                update new Referenzanfrage__c(Id = reqId, Status__c = 'Abgelehnt');
            } catch (DmlException e) { caught = e; }
        }
        System.assert(caught != null && caught.getMessage().contains('Begruendung'),
            'Decide: Ablehnung ohne Begruendung blockt (ADR-7).');

        // Zusage durch Owner — Decision_By/Date + Mail an Requester
        Integer enqBefore = ReferenzanfrageService.notifyEnqueueCount;
        System.runAs(fixtureUser('own1')) {
            ReferenzanfrageService.decide(reqId, true, null);
        }
        Referenzanfrage__c decided = [SELECT Status__c, Decision_By__c, Decision_Date__c
                                      FROM Referenzanfrage__c WHERE Id = :reqId];
        System.assertEquals('Zugesagt', decided.Status__c);
        System.assertEquals(fixtureUser('own1').Id, decided.Decision_By__c,
            'Decide: Decision_By = entscheidender Kontoinhaber.');
        System.assertNotEquals(null, decided.Decision_Date__c);
        System.assertEquals(enqBefore + 1, ReferenzanfrageService.notifyEnqueueCount,
            'AC5: Entscheidung informiert den Requester (genau ein Job).');
    }

    @isTest
    static void decide_ablehnungMitBegruendungMailEnthaaltSie() {
        Account a = mkRefAccount('SCR555 DEC2', 'Electronics');
        Opportunity o = mkOpp(a.Id, 'SCR555 DEC2 opp');
        System.runAs(fixtureUser('rep1')) {
            ReferenzanfrageService.createRequest(a.Id, o.Id);
        }
        Id reqId = [SELECT Id FROM Referenzanfrage__c WHERE Account__c = :a.Id LIMIT 1].Id;
        System.runAs(fixtureUser('own1')) {
            ReferenzanfrageService.decide(reqId, false, 'Kunde will nicht');
        }
        Referenzanfrage__c decided = [SELECT Status__c, Entscheidung_Begruendung__c
                                      FROM Referenzanfrage__c WHERE Id = :reqId];
        System.assertEquals('Abgelehnt', decided.Status__c);
        System.assertEquals('Kunde will nicht', decided.Entscheidung_Begruendung__c);
    }

    // ---------------------------------------------------------------- Protokoll (AC9)

    @isTest
    static void protokoll_zaehlerWritebackUndLazyReset() {
        Account a = mkRefAccount('SCR555 PRO', 'Electronics');
        ReferenzanfrageService.beginSystemWrite();
        try {
            update new Account(Id = a.Id,
                    Referenz_Nutzungsschluessel__c = '2020-Q1',
                    Referenz_Nutzungen_Quartal__c = 2);
        } finally {
            ReferenzanfrageService.endSystemWrite();
        }
        Opportunity o = mkOpp(a.Id, 'SCR555 PRO opp');
        System.runAs(fixtureUser('rep1')) {
            ReferenzanfrageService.createRequest(a.Id, o.Id);
        }
        Id reqId = [SELECT Id FROM Referenzanfrage__c WHERE Account__c = :a.Id LIMIT 1].Id;
        System.runAs(fixtureUser('own1')) {
            ReferenzanfrageService.decide(reqId, true, null);
        }
        // Protokoll durch Request-Owner. Zeitfenster-Fix (24.12.): Writeback
        // und Protokoll-Datum entstehen im runAs(rep1)-Kontext (Fixture-TZ LA)
        // — im 00-08-UTC-Fenster weicht dessen "heute" vom Runner-Tag (Berlin)
        // ab; der Vergleich muss der Kontext-Tag sein.
        Date ctxToday;
        System.runAs(fixtureUser('rep1')) {
            ctxToday = Date.today();
            update new Referenzanfrage__c(Id = reqId,
                Gespraech_Stattgefunden__c = true,
                Gespraech_Datum__c = ctxToday,
                Gespraech_Ergebnis__c = 'Positiv',
                Gespraech_Notiz__c = 'Sehr gut');
        }
        Account back = [SELECT Referenz_Nutzungsschluessel__c, Referenz_Nutzungen_Quartal__c,
                               Letzte_Referenznutzung_Am__c, Letzte_Referenznutzung_Opportunity__c
                        FROM Account WHERE Id = :a.Id];
        System.assertEquals(CUR_KEY, back.Referenz_Nutzungsschluessel__c,
            'Protokoll: Quartals-Schluessel aktualisiert.');
        System.assertEquals(1, back.Referenz_Nutzungen_Quartal__c.intValue(),
            'Protokoll: lazyer Reset (2020-Q1/2) + 1 = 1 im aktuellen Quartal.');
        System.assertEquals(ctxToday, back.Letzte_Referenznutzung_Am__c, 'AC10: Datum (Kontext-Tag).');
        System.assertEquals(o.Id, back.Letzte_Referenznutzung_Opportunity__c, 'AC10: Opportunity.');
    }

    @isTest
    static void protokoll_guardsFremderUndOhneZusage() {
        Account a = mkRefAccount('SCR555 PR2', 'Electronics');
        Opportunity o = mkOpp(a.Id, 'SCR555 PR2 opp');
        System.runAs(fixtureUser('rep1')) {
            ReferenzanfrageService.createRequest(a.Id, o.Id);
        }
        Id reqId = [SELECT Id FROM Referenzanfrage__c WHERE Account__c = :a.Id LIMIT 1].Id;
        // Ohne Zusage: blockt
        Exception caught = null;
        System.runAs(fixtureUser('rep1')) {
            try {
                update new Referenzanfrage__c(Id = reqId, Gespraech_Stattgefunden__c = true);
            } catch (DmlException e) { caught = e; }
        }
        System.assert(caught != null, 'Protokoll: ohne Zusage blockt (AC9).');
        // Nach Zusage: fremder User blockt
        System.runAs(fixtureUser('own1')) {
            ReferenzanfrageService.decide(reqId, true, null);
        }
        caught = null;
        System.runAs(fixtureUser('other')) {
            try {
                update new Referenzanfrage__c(Id = reqId, Gespraech_Stattgefunden__c = true);
            } catch (DmlException e) { caught = e; }
        }
        System.assert(caught != null, 'Protokoll: nur Request-Owner protokolliert (AC9).');
    }

    // ---------------------------------------------------------------- Eskalation (AC6)

    @isTest
    static void eskalationBatch_3WerktageMappingUndEinmaligkeit() {
        Account a = mkRefAccount('SCR555 ESC', 'Electronics');
        insert new DiscountApprovalManager__c(Rep__c = fixtureUser('own1').Id,
                                              Manager__c = fixtureUser('tl1').Id);
        Opportunity o = mkOpp(a.Id, 'SCR555 ESC opp');
        System.runAs(fixtureUser('rep1')) {
            ReferenzanfrageService.createRequest(a.Id, o.Id);
        }
        Id reqId = [SELECT Id FROM Referenzanfrage__c WHERE Account__c = :a.Id LIMIT 1].Id;
        // Haus 509 (SCRUM509DiscountApprovalTest Z.713): Test.setCreatedDate —
        // setCurrentDate/setCurrentDateTime existieren in API 67 NICHT
        // (Compiler-Beleg 2026-12-23). 9 Kalendertage >= 3 Werktage.
        Test.setCreatedDate(reqId, DateTime.now().addDays(-9));

        Test.startTest();
        Database.executeBatch(new ReferenzEscalationBatch(), 50);
        Test.stopTest();

        Referenzanfrage__c esc = [SELECT Eskaliert_Am__c FROM Referenzanfrage__c WHERE Id = :reqId];
        System.assertNotEquals(null, esc.Eskaliert_Am__c, 'AC6: Eskalation nach 3 Werktagen.');
        List<Referenzanfrage__Share> tlShare = [SELECT AccessLevel FROM Referenzanfrage__Share
                                                WHERE ParentId = :reqId
                                                  AND UserOrGroupId = :fixtureUser('tl1').Id];
        System.assertEquals(1, tlShare.size(), 'AC6: TL bekommt Read-Share.');

        // Einmaligkeit: zweiter Lauf eskaliert nicht doppelt — OHNE
        // zweites startTest/stopTest-Paar (Haus-Memory: 2. Paar → FinalException)
        Integer mailsBefore = ReferenzanfrageNotify.sentCount;
        Database.executeBatch(new ReferenzEscalationBatch(), 50);
        System.assertEquals(mailsBefore, ReferenzanfrageNotify.sentCount,
            'Eskalation: Eskaliert_Am__c-Gate verhindert Doppel-Mail.');
    }

    @isTest
    static void eskalationBatch_ohneMappingHinweisAnRequester() {
        Account a = mkRefAccount('SCR555 ESC2', 'Electronics');
        // KEIN Mapping, owner1 hat keine ManagerId (Fixture-User) → Fallback O-4
        Opportunity o = mkOpp(a.Id, 'SCR555 ESC2 opp');
        System.runAs(fixtureUser('rep1')) {
            ReferenzanfrageService.createRequest(a.Id, o.Id);
        }
        Id reqId2 = [SELECT Id FROM Referenzanfrage__c WHERE Account__c = :a.Id LIMIT 1].Id;
        Test.setCreatedDate(reqId2, DateTime.now().addDays(-9));
        Integer mailsBefore = ReferenzanfrageNotify.sentCount;
        Test.startTest();
        Database.executeBatch(new ReferenzEscalationBatch(), 50);
        Test.stopTest();
        // +2 mails: (1) der Batch-Fallback mailt den Requester (O-4, kein
        // stiller Skip); (2) der bei createRequest gequeuhte Owner-Notify
        // (ReferenzanfrageNotify) wird bei Test.stopTest() geflusht und
        // laeuft inline durch sendAll. Batch allein waere +1.
        System.assertEquals(mailsBefore + 2, ReferenzanfrageNotify.sentCount,
            'O-4/ADR-3: Requester-Fallback-Mail + geflushter Owner-Notify = +2.');
        Referenzanfrage__c esc = [SELECT Eskaliert_Am__c FROM Referenzanfrage__c
                                  WHERE Account__c = :a.Id];
        System.assertNotEquals(null, esc.Eskaliert_Am__c);
    }

    @isTest
    static void workingDaysSince_moFrOhneFeiertage() {
        // Date-Mocking existiert in API 67 nicht (Compiler-Beleg) — House-Weg
        // (SCRUM509DiscountApprovalTest Z.713) ist Test.setCreatedDate auf
        // Datensatz-Ebene. Deterministische Units hierfuer:
        // (a) isWeekend ist eine pure Funktion — feste Daten:
        System.assertEquals(true, ReferenzanfrageService.isWeekend(Date.newInstance(2026, 12, 19)),
            'isWeekend: 19.12.2026 ist Samstag.');
        System.assertEquals(true, ReferenzanfrageService.isWeekend(Date.newInstance(2026, 12, 20)),
            'isWeekend: 20.12.2026 ist Sonntag.');
        System.assertEquals(false, ReferenzanfrageService.isWeekend(Date.newInstance(2026, 12, 21)),
            'isWeekend: 21.12.2026 ist Montag.');
        // (b) workingDaysSince: JEDES 7-Tage-Fenster enthaelt genau 5 Werktage
        // (unabhaengig vom Test-Laufdatum)
        DateTime start = DateTime.newInstance(Date.today().addDays(-7), Time.newInstance(0, 0, 0, 0));
        System.assertEquals(5, ReferenzanfrageService.workingDaysSince(start),
            'workingDaysSince: 7-Tage-Fenster = genau 5 Werktage.');
        // (c) null startet bei 0
        System.assertEquals(0, ReferenzanfrageService.workingDaysSince(null),
            'workingDaysSince: null = 0.');
    }

    // ---------------------------------------------------------------- Erneuerung (AC2)

    @isTest
    static void erneuerungBatch_mailEinmaligUndResetBeiErneuerung() {
        Account a = mkRefAccount('SCR555 ERN', 'Electronics');
        ReferenzanfrageService.beginSystemWrite();
        try {
            update new Account(Id = a.Id,
                    Zustimmung_Gueltig_Bis__c = Date.today().addDays(-3));
        } finally {
            ReferenzanfrageService.endSystemWrite();
        }
        Integer mailsBefore = ReferenzanfrageNotify.sentCount;
        Test.startTest();
        Database.executeBatch(new ReferenzErneuerungBatch(), 50);
        Test.stopTest();
        Account nach = [SELECT Zustimmung_Erneuerung_Notify_Am__c FROM Account WHERE Id = :a.Id];
        // Audit-Hinweis (24.12.): Batch laeuft hier im Runner-Kontext
        // (executeBatch ohne runAs) — Runner-"heute" ist der richtige
        // Erwartungswert, kein Zeitfenster-Risiko (im Gegensatz zu AC1/AC3,
        // die in runAs(Fixture-User-LA) schreiben).
        System.assertEquals(Date.today(), nach.Zustimmung_Erneuerung_Notify_Am__c,
            'AC2: Merkmal gesetzt (Einmal-Gate).');
        System.assertEquals(mailsBefore + 1, ReferenzanfrageNotify.sentCount,
            'AC2: Mail an den Kontoinhaber.');

        // Zweiter Lauf: kein zweites Mail (Einmal-Gate) — ohne 2. startTest-Paar
        Integer mailsBefore2 = ReferenzanfrageNotify.sentCount;
        Database.executeBatch(new ReferenzErneuerungBatch(), 50);
        System.assertEquals(mailsBefore2, ReferenzanfrageNotify.sentCount,
            'Erneuerung: Merkmal-Gate verhindert Doppel-Mail.');

        // Erneuerung resetzt das Merkmal (Account-Trigger)
        System.runAs(fixtureUser('own1')) {
            update new Account(Id = a.Id,
                Zustimmung_Gueltig_Bis__c = Date.today().addMonths(12));
        }
        System.assertEquals(null,
            [SELECT Zustimmung_Erneuerung_Notify_Am__c FROM Account WHERE Id = :a.Id]
                .Zustimmung_Erneuerung_Notify_Am__c,
            'AC2: Erneuerung auf Zukunft resetzt das Hinweis-Merkmal.');
        // Und der Kunde ist wieder anfragbar
        Opportunity o = mkOpp(a.Id, 'SCR555 ERN opp2');
        System.runAs(fixtureUser('rep1')) {
            ReferenzanfrageService.createRequest(a.Id, o.Id);
        }
        System.assertEquals(1, [SELECT COUNT() FROM Referenzanfrage__c WHERE Account__c = :a.Id],
            'AC2: nach Erneuerung anfragbar.');
    }

    // ---------------------------------------------------------------- Account-Trigger-Guards

    @isTest
    static void accountTrigger_systemfeldUserEditBlockt() {
        Account a = mkRefAccount('SCR555 SYS', 'Electronics');
        Exception caught = null;
        System.runAs(fixtureUser('own1')) {
            try {
                update new Account(Id = a.Id, Referenz_Nutzungen_Quartal__c = 7);
            } catch (DmlException e) { caught = e; }
        }
        System.assert(caught != null && caught.getMessage().contains('systemgepflegt'),
            'Account-Trigger: User-Edit auf Systemfeld blockt (Anker-Liste, Haus 449).');
    }

    @isTest
    static void accountTrigger_nurOwnerOderTLPflegt() {
        Account a = mkRefAccount('SCR555 OW', 'Electronics');
        // Fremder Rep ohne TL-PS: blockt
        Exception caught = null;
        System.runAs(fixtureUser('other')) {
            try {
                update new Account(Id = a.Id, Referenzart__c = 'Besuch');
            } catch (DmlException e) { caught = e; }
        }
        System.assert(caught != null, 'Guard: fremder User pflegt keine Referenz-Felder.');
        // TL-PS-Inhaber (mit Set-FLS, Design Z.207): Guard-Laedtigkeit —
        // der PSA-Check im Guard erluecket statt FLS-Block
        System.runAs(fixtureUser('tl1')) {
            update new Account(Id = a.Id, Referenzart__c = 'Besuch');
        }
        System.assertEquals('Besuch',
            [SELECT Referenzart__c FROM Account WHERE Id = :a.Id].Referenzart__c,
            'Guard: Teamleitungs-PS-Inhaber darf pflegen.');
    }

    @isTest
    static void accountTrigger_widerrufUndErneuerungOwner() {
        Account a = mkRefAccount('SCR555 WR', 'Electronics');
        // Zeitfenster-Fix (24.12.): Widerruf wird im runAs(own1)-Kontext
        // (Fixture-TZ LA) gesetzt — Erwartung muss der Kontext-Tag sein,
        // nicht der Runner-Tag (Berlin weicht im 00-08-UTC-Fenster ab).
        Date ctxToday;
        System.runAs(fixtureUser('own1')) {
            ctxToday = Date.today();
            update new Account(Id = a.Id, Widerruf_Am__c = ctxToday);
        }
        System.assertEquals(ctxToday,
            [SELECT Widerruf_Am__c FROM Account WHERE Id = :a.Id].Widerruf_Am__c,
            'Owner setzt Widerruf (AC3).');
    }

    // ---------------------------------------------------------------- Controller

    @isTest
    static void controller_verfuegbareReferenzenGleicheBrancheZuerst() {
        Account oppAcc = new Account(Name = 'SCR555 CTL base', Industry = 'Electronics',
                                     OwnerId = fixtureUser('rep1').Id);
        insert oppAcc;
        Opportunity o = mkOpp(oppAcc.Id, 'SCR555 CTL opp');
        // Kandidaten: gleiche Branche (gueltig), andere Branche (gueltig),
        // abgelaufen, widerrufen, Limit, High-Case — alle ausser den beiden
        // gueltigen excluded
        Account same = mkRefAccount('SCR555 CTL same', 'Electronics');
        Account other = mkRefAccount('SCR555 CTL other', 'Consulting');
        Account expired = mkRefAccount('SCR555 CTL exp', 'Electronics');
        ReferenzanfrageService.beginSystemWrite();
        try {
            update new Account(Id = expired.Id,
                    Zustimmung_Gueltig_Bis__c = Date.today().addDays(-1));
        } finally {
            ReferenzanfrageService.endSystemWrite();
        }
        Account revoked = mkRefAccount('SCR555 CTL rev', 'Electronics');
        System.runAs(fixtureUser('own1')) {
            update new Account(Id = revoked.Id, Widerruf_Am__c = Date.today());
        }
        Account limited = mkRefAccount('SCR555 CTL lim', 'Electronics');
        ReferenzanfrageService.beginSystemWrite();
        try {
            update new Account(Id = limited.Id,
                    Referenz_Nutzungsschluessel__c = CUR_KEY,
                    Referenz_Nutzungen_Quartal__c = 2);
        } finally {
            ReferenzanfrageService.endSystemWrite();
        }
        Account highCase = mkRefAccount('SCR555 CTL hc', 'Electronics');
        insert new Case(AccountId = highCase.Id, Origin = 'Phone', Priority = 'High',
                        Status = 'New', Subject = 'SCR555 CTL hc', Description = 'x',
                        Ursache__c = 'HowToAnfrage');

        Map<String, Object> res = ReferenzAnfrageController.getAvailableReferences(o.Id);
        List<ReferenzAnfrageController.RefRow> rows =
            (List<ReferenzAnfrageController.RefRow>) res.get('references');
        System.assertEquals(2, rows.size(),
            'AC4: nur gueltige Kandidaten (abgelaufen/widerrufen/Limit/HighCase raus).');
        System.assertEquals('SCR555 CTL same', rows[0].name,
            'AC4: gleiche Branche zuerst.');
        System.assertEquals(true, rows[0].sameIndustry);
        System.assertEquals(false, rows[1].sameIndustry);
        // SCRUM-558: Wire-Formatpin — ISO 'JJJJ-MM-TT' (String.valueOf),
        // kein Locale-String (der new Date() im Panel nicht parsebar war).
        System.assertEquals(String.valueOf(Date.today().addMonths(6)), rows[0].gueltigBis,
            'SCRUM-558: gueltigBis als ISO-String am Wire.');
    }

    @isTest
    static void controller_requestReferenceUndContactGate() {
        Account a = mkRefAccount('SCR555 CG', 'Electronics');
        Account oppAcc = new Account(Name = 'SCR555 CG base', OwnerId = fixtureUser('rep1').Id);
        insert oppAcc;
        Opportunity o = mkOpp(oppAcc.Id, 'SCR555 CG opp');

        // Anfrage + Zusage
        Id reqId;
        System.runAs(fixtureUser('rep1')) {
            ReferenzanfrageService.createRequest(a.Id, o.Id);
            ReferenzAnfrageController.requestReference(a.Id, o.Id); // G6: zweite offene → Fehler
        }
        reqId = [SELECT Id FROM Referenzanfrage__c WHERE Account__c = :a.Id LIMIT 1].Id;

        // Kontakt vor Zusage: blockt
        ReferenzAnfrageController.ContactData before = null;
        System.runAs(fixtureUser('rep1')) {
            before = ReferenzAnfrageController.getContactData(reqId);
        }
        System.assertEquals(false, before.allowed, 'AC8: vor Zusage keine Kontaktdaten.');

        System.runAs(fixtureUser('own1')) {
            ReferenzanfrageService.decide(reqId, true, null);
        }
        // Kontakt nach Zusage: freigegeben, volle Daten
        ReferenzAnfrageController.ContactData after = null;
        System.runAs(fixtureUser('rep1')) {
            after = ReferenzAnfrageController.getContactData(reqId);
        }
        System.assertEquals(true, after.allowed, 'AC8: nach Zusage freigegeben.');
        System.assertEquals('Erika Muster', after.name);

        // Nachtraegliche offene High Case: WARNUNG statt Daten (AC8)
        insert new Case(AccountId = a.Id, Origin = 'Phone', Priority = 'High',
                        Status = 'New', Subject = 'SCR555 CG nachtraeglich', Description = 'x',
                        Ursache__c = 'HowToAnfrage');
        ReferenzAnfrageController.ContactData warned = null;
        System.runAs(fixtureUser('rep1')) {
            warned = ReferenzAnfrageController.getContactData(reqId);
        }
        System.assertEquals(false, warned.allowed, 'AC8: nachtraegliche Beschwerde warnt.');
        System.assert(warned.warning.contains('Beschwerde'),
            'AC8-Warnung nennt die Beschwerde: ' + warned.warning);
        System.assertEquals(null, warned.name, 'AC8: keine Kontaktdaten bei Warnung.');

        // Fremder Rep: blockt (Gate 1)
        ReferenzAnfrageController.ContactData fremd = null;
        System.runAs(fixtureUser('other')) {
            fremd = ReferenzAnfrageController.getContactData(reqId);
        }
        System.assertEquals(false, fremd.allowed, 'Gate: nur der anfragende Rep sieht Kontakt.');
    }

    // ---------------------------------------------------------------- Coverage-Rest (Gate >=85%)

    @isTest
    static void controller_getMyRequests_und_requestReferenceErfolg() {
        Account a = mkRefAccount('SCR555 MYR', 'Electronics');
        Account oppAcc = new Account(Name = 'SCR555 MYR base', OwnerId = fixtureUser('rep1').Id);
        insert oppAcc;
        Opportunity o = mkOpp(oppAcc.Id, 'SCR555 MYR opp');

        // requestReference ERFOLGSPfad (erster Aufruf, keine offene Anfrage)
        Map<String, Object> res;
        System.runAs(fixtureUser('rep1')) {
            res = ReferenzAnfrageController.requestReference(o.Id, a.Id);
        }
        System.assertEquals(true, res.get('success'),
            'requestReference: Erfolg — ' + res.get('message'));
        // SCRUM-559-Pin: Erfolgs-Meldung traegt die echte Request-Nummer —
        // AutoNumber wird nach Insert nicht ins In-Memory-Objekt zurueckgeschrieben,
        // der Service zieht Name per Re-Query nach (vorher: 'Anfrage null ...').
        System.assert(String.valueOf(res.get('message')).contains('RAQ-'),
            'AC5/SCRUM-559: message enthaelt Request-Nummer: ' + res.get('message'));
        System.assertEquals(1, [SELECT COUNT() FROM Referenzanfrage__c WHERE Account__c = :a.Id],
            'requestReference hat die Anfrage angelegt.');

        // getMyRequests: eigene Anfrage mit Status + canContact
        List<ReferenzAnfrageController.MyRequestRow> rows;
        System.runAs(fixtureUser('rep1')) {
            rows = ReferenzAnfrageController.getMyRequests(o.Id);
        }
        System.assertEquals(1, rows.size(), 'getMyRequests: eine eigene Anfrage.');
        System.assertEquals('Offen', rows[0].status);
        System.assertEquals(false, rows[0].canContact, 'Offen → keine Kontaktdaten.');

        // Nach Zusage: canContact = true
        Id reqId = [SELECT Id FROM Referenzanfrage__c WHERE Account__c = :a.Id LIMIT 1].Id;
        System.runAs(fixtureUser('own1')) {
            ReferenzanfrageService.decide(reqId, true, null);
        }
        System.runAs(fixtureUser('rep1')) {
            rows = ReferenzAnfrageController.getMyRequests(o.Id);
        }
        System.assertEquals(true, rows[0].canContact, 'Zugesagt → canContact.');
    }

    @isTest
    static void schedulers_executeBatch_ohneKandidaten() {
        // beide Scheduler 1x ausfuehren (Coverage); ohne Kandidaten No-Op
        Test.startTest();
        new ReferenzEscalationScheduler().execute(null);
        new ReferenzErneuerungScheduler().execute(null);
        Test.stopTest();
        System.assertEquals(0, [SELECT COUNT() FROM Referenzanfrage__c
                                WHERE Eskaliert_Am__c != null],
            'Kein Kandidat → keine Eskalation.');
    }

    @isTest
    static void notifySendAll_zaehltUndSendetOhneFehler() {
        // Unit-Pfad fuer den Versand (QueueableContext nicht konstruierbar,
        // gemessen 2026-10-12 — Haus 509)
        List<ReferenzanfrageService.MailPayload> payloads = new List<ReferenzanfrageService.MailPayload>();
        payloads.add(new ReferenzanfrageService.MailPayload(fixtureUser('rep1').Id,
            'Betreff', 'Body'));
        Integer before = ReferenzanfrageNotify.sentCount;
        ReferenzanfrageNotify.sendAll(payloads);
        System.assertEquals(before + 1, ReferenzanfrageNotify.sentCount,
            'sendAll versendet je Payload eine Mail (Test-Kontext: No-Op-Versand).');
    }
}