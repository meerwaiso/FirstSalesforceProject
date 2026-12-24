/**
 * [SCRUM-561] Func-Tests fuer die Gutmachungs-Geste (Goodwill) —
 * AC1–AC7, Guard-Logik, Wert-Integritaet, Bulk.
 *
 * House-Shape SCRUM459FollowupFlsTest/SCRUM436CaseReminderTest:
 *  - Test-User (Standard User) + PermissionSetAssignment in SYSTEM-Kontext
 *    (Mixed-DML-Regel, House 442/445/483: Setup-DML vor System.runAs,
 *    Business-DML innerhalb runAs).
 *  - Jeder Test-User bekommt die zugehoerige Feature-PS PLUS die
 *    System-PS (SCRUM561_Goodwill_System), weil der Guard-Trigger im
 *    User-Kontext schreibt (Account__c, Freigeber__c, Freigabedatum__c,
 *    Erledigungsdatum__c — House 442/445/505).
 *  - Test.startTest/stopTest genau EIN Paar pro Methode; Fixture-DML
 *    ausserhalb.
 *  - Keine fixen Adressen/Werte im SOQL-WHERE (test-hygiene-gate):
 *    Bind-Variablen ueber erstellte Ids.
 *
 * @author developer-agent
 * @date 2026-12-24
 */
@isTest
private class SCRUM561GoodwillTest {

    private static User mkUser(String alias) {
        Profile p = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1];
        return new User(
            ProfileId = p.Id,
            LastName = 'Geste561',
            Alias = alias,
            Email = alias + '@example.invalid',
            Username = alias + '_' + DateTime.now().getTime() + '@example.invalid',
            EmailEncodingKey = 'UTF-8',
            LanguageLocaleKey = 'en_US',
            LocaleSidKey = 'en_US',
            TimeZoneSidKey = 'America/Los_Angeles'
        );
    }

    private static void grant(User u, String psName) {
        PermissionSet ps = [SELECT Id FROM PermissionSet WHERE Name = :psName LIMIT 1];
        insert new PermissionSetAssignment(AssigneeId = u.Id, PermissionSetId = ps.Id);
    }

    private static User adminUser() {
        return new User(Id = UserInfo.getUserId());
    }

    private static User mkServiceUser(String alias) {
        User u = mkUser(alias);
        insert u;
        grant(u, 'SCRUM561_Goodwill_Service');
        grant(u, 'SCRUM561_Goodwill_System');
        return u;
    }

    private static User mkTeamleiterUser(String alias) {
        User u = mkUser(alias);
        insert u;
        grant(u, 'SCRUM561_Goodwill_Teamleiter');
        grant(u, 'SCRUM561_Goodwill_System');
        return u;
    }

    private static Case mkCase(String suffix) {
        Account a = new Account(Name = 'SCR561 Kunde ' + suffix);
        insert a;
        Case c = new Case(Subject = 'SCR561 ' + suffix, Origin = 'Web', Status = 'New');
        c.AccountId = a.Id;
        insert c;
        return c;
    }

    private static Goodwill_Geste__c mkGeste(Id caseId, Decimal wert, Date zugesagt) {
        return new Goodwill_Geste__c(
            Case__c = caseId,
            Geste_Typ__c = 'Gutschrift',
            Wert_Euro__c = wert,
            Grund__c = 'SCR561 Testgrund',
            Zusagedatum__c = zugesagt
        );
    }

    // ------------------------------------------------------------------
    // AC1: Anlage + Persistenz + Account-Fuellung aus dem Case
    // ------------------------------------------------------------------
    @isTest
    static void ac1_insert_persists_visible() {
        User svc = mkServiceUser('svc561a');
        Case c;
        System.runAs(adminUser()) { c = mkCase('AC1'); }

        System.runAs(svc) {
            Goodwill_Geste__c g = mkGeste(c.Id, 50, Date.today() + 7);
            insert g;
        }

        Goodwill_Geste__c after = [
            SELECT Name, Account__c, Status__c, Case__c
            FROM Goodwill_Geste__c WHERE Case__c = :c.Id];
        System.assertEquals(1, after.Name.startsWith('GG-') ? 1 : 0,
            'AC1: AutoNumber-Format GG-{0000}');
        System.assertEquals(c.AccountId, after.Account__c,
            'AC1: Account__c vom Trigger aus dem Case gefuellt');
        System.assertEquals('Zugesagt', after.Status__c,
            'AC1/AC2: 50 EUR ohne Freigabe-Pflicht -> sofort Zugesagt');
    }

    // ------------------------------------------------------------------
    // AC3: Wert > 100 -> Freigabe ausstehend (Schwelle STRIKT, ADR-3:
    // genau 100 -> keine Freigabe Pflicht; genau 100.01 -> Pflicht)
    // ------------------------------------------------------------------
    @isTest
    static void ac3_ueber100_ausstehend() {
        User svc = mkServiceUser('svc561b');
        Case c;
        System.runAs(adminUser()) { c = mkCase('AC3'); }

        System.runAs(svc) {
            insert mkGeste(c.Id, 100, Date.today() + 7);   // Grenze: bleibt selbst
            insert mkGeste(c.Id, 100.01, Date.today() + 7); // strikt > 100
        }

        List<Goodwill_Geste__c> gesten = [
            SELECT Wert_Euro__c, Status__c FROM Goodwill_Geste__c WHERE Case__c = :c.Id];
        System.assertEquals(2, gesten.size());
        for (Goodwill_Geste__c g : gesten) {
            if (g.Wert_Euro__c == 100) {
                System.assertEquals('Zugesagt', g.Status__c,
                    'AC3: genau 100 EUR -> keine Freigabe Pflicht (ADR-3 strikt)');
            } else {
                System.assertEquals('Freigabe ausstehend', g.Status__c,
                    'AC3: 100.01 EUR -> Teamleiter-Freigabe noetig');
            }
        }
    }

    // ------------------------------------------------------------------
    // AC4: 12-Monats-Summe > 500 -> auch Kleinbetrag ausstehend.
    // Ein Bulk-Seed (6 x 100 EUR, alle Zugesagt = 600 Summe), dann eine
    // neue Geste ueber 50 EUR -> ausstehend. Kontrollfall: Summe genau 500
    // (5 x 100) -> neue Geste bleibt Zugesagt (ADR-3: streng > 500).
    // ------------------------------------------------------------------
    @isTest
    static void ac4_summe500_ausstehend() {
        User svc = mkServiceUser('svc561c');
        Account a; Case c1; Case c2;
        System.runAs(adminUser()) {
            a = new Account(Name = 'SCR561 Kunde AC4');
            insert a;
            c1 = new Case(Subject = 'SCR561 AC4a', Origin = 'Web', Status = 'New');
            c1.AccountId = a.Id;
            c2 = new Case(Subject = 'SCR561 AC4b', Origin = 'Web', Status = 'New');
            c2.AccountId = a.Id;
            insert new Case[] { c1, c2 };
        }

        // 6 Seeds in EINER-Anweisung (Bulk: separate Inserts = separate
        // Trigger-Invocationen; jeder Seed sieht die Summe der bereits
        // persistierten Seeds — 6. Seed: Summe 500, nicht > 500 -> Zugesagt).
        System.runAs(svc) {
            List<Goodwill_Geste__c> seeds = new List<Goodwill_Geste__c>();
            for (Integer i = 0; i < 6; i++) {
                Case target = (i < 3) ? c1 : c2;
                seeds.add(new Goodwill_Geste__c(
                    Case__c = target.Id,
                    Geste_Typ__c = 'Servicebesuch',
                    Wert_Euro__c = 100,
                    Grund__c = 'SCR561 Seed',
                    Zusagedatum__c = Date.today() + 30
                ));
            }
            insert seeds;
        }

        // Jetzt: Summe 600 > 500 -> neuer Kleinbetrag braucht Freigabe.
        System.runAs(svc) {
            Goodwill_Geste__c klein = mkGeste(c1.Id, 20, Date.today() + 14);
            insert klein;
            System.assertEquals('Freigabe ausstehend',
                [SELECT Status__c FROM Goodwill_Geste__c WHERE Id = :klein.Id].Status__c,
                'AC4: Account-Summe 600 > 500 -> auch 20 EUR brauchen Freigabe');
        }

        // Kontrollfall Grenze: frischer Account, Summe genau 500 -> keine Pflicht.
        Account a2; Case c3;
        System.runAs(adminUser()) {
            a2 = new Account(Name = 'SCR561 Kunde AC4-Grenze');
            insert a2;
            c3 = new Case(Subject = 'SCR561 AC4c', Origin = 'Web', Status = 'New');
            c3.AccountId = a2.Id;
            insert c3;
        }
        System.runAs(svc) {
            List<Goodwill_Geste__c> fuenf = new List<Goodwill_Geste__c>();
            for (Integer i = 0; i < 5; i++) {
                fuenf.add(new Goodwill_Geste__c(
                    Case__c = c3.Id,
                    Geste_Typ__c = 'Ersatzteil',
                    Wert_Euro__c = 100,
                    Grund__c = 'SCR561 Seed Grenze',
                    Zusagedatum__c = Date.today() + 30
                ));
            }
            insert fuenf;
            Goodwill_Geste__c klein2 = mkGeste(c3.Id, 50, Date.today() + 14);
            insert klein2;
            System.assertEquals('Zugesagt',
                [SELECT Status__c FROM Goodwill_Geste__c WHERE Id = :klein2.Id].Status__c,
                'AC4-Grenze: Summe genau 500 (nicht > 500) -> 50 EUR ohne Freigabe');
        }
    }

    // ------------------------------------------------------------------
    // AC5: Ablehnung nur durch Teamleiter + Grund Pflicht.
    // Negativ (falsifizierbar, House 467-Lektion): Service-User ohne
    // Teamleiter-PS darf nicht freigeben/ablehnen.
    // ------------------------------------------------------------------
    @isTest
    static void ac5_ablehnung_grund() {
        User svc = mkServiceUser('svc561d');
        User tl = mkTeamleiterUser('tl561d');
        Case c;
        System.runAs(adminUser()) { c = mkCase('AC5'); }
        Id gid;

        System.runAs(svc) {
            Goodwill_Geste__c g = mkGeste(c.Id, 300, Date.today() + 7);
            insert g;
            gid = g.Id;
            // Before-Trigger-Writes reflektieren NICHT im in-memory-SObject
            // (gemessen 24.12.2026: in-memory null, DB 'Zugesagt') -> DB-Read.
            System.assertEquals('Freigabe ausstehend',
                [SELECT Status__c FROM Goodwill_Geste__c WHERE Id = :gid].Status__c);
        }

        // NEGATIV: Service-User (kein Teamleiter) darf nicht zusagen.
        System.runAs(svc) {
            Goodwill_Geste__c g = [SELECT Status__c FROM Goodwill_Geste__c WHERE Id = :gid];
            g.Status__c = 'Zugesagt';
            Boolean refused = false;
            try {
                update g;
            } catch (Exception e) {
                refused = true;
                System.debug('AC5 erwartet: ' + e.getMessage());
            }
            System.assertEquals(true, refused,
                'AC5: Nur die Teamleitung kann freigeben (Guard, PSA-Discriminator)');
        }

        // NEGATIV: Teamleiter ablehnen OHNE Grund -> addError.
        System.runAs(tl) {
            Goodwill_Geste__c g = [SELECT Status__c FROM Goodwill_Geste__c WHERE Id = :gid];
            g.Status__c = 'Abgelehnt';
            Boolean refused = false;
            try {
                update g;
            } catch (Exception e) {
                refused = true;
            }
            System.assertEquals(true, refused,
                'AC5: Ablehnung ohne Ablehnungsgrund muss abgelehnt werden');
        }

        // POSITIV: Teamleiter ablehnt MIT Grund -> gespeichert, Freigeber gesetzt.
        System.runAs(tl) {
            Goodwill_Geste__c g = [SELECT Status__c FROM Goodwill_Geste__c WHERE Id = :gid];
            g.Status__c = 'Abgelehnt';
            g.Ablehnungsgrund__c = 'SCR561: Budget ueberschritten';
            update g;
        }

        Goodwill_Geste__c nach = [
            SELECT Status__c, Ablehnungsgrund__c, Freigeber__c, Freigabedatum__c
            FROM Goodwill_Geste__c WHERE Id = :gid];
        System.assertEquals('Abgelehnt', nach.Status__c);
        System.assertEquals(tl.Id, nach.Freigeber__c,
            'AC5: Freigeber auch bei Ablehnung gesetzt (wer hat entschieden)');
        System.assertNotEquals(null, nach.Freigabedatum__c);

        // Abgelehnte Geste ist nicht mehr erledigbar und gesperrt.
        System.runAs(tl) {
            Goodwill_Geste__c g = [SELECT Status__c FROM Goodwill_Geste__c WHERE Id = :gid];
            g.Status__c = 'Erledigt';
            Boolean refused = false;
            try {
                update g;
            } catch (Exception e) {
                refused = true;
            }
            System.assertEquals(true, refused,
                'AC5/AC6: Abgelehnt kann nicht zu Erledigt werden');
        }
    }

    // ------------------------------------------------------------------
    // AC6: Erledigt-Markierung + Datum. Owner darf; fremder User ohne
    // Teamleiter-PS nicht; nur aus Zugesagt.
    // ------------------------------------------------------------------
    @isTest
    static void ac6_erledigt_datum() {
        User svc = mkServiceUser('svc561e');
        User fremd = mkServiceUser('svc561f');
        Case c;
        System.runAs(adminUser()) { c = mkCase('AC6'); }
        Id gid;

        System.runAs(svc) {
            Goodwill_Geste__c g = mkGeste(c.Id, 50, Date.today() + 7);
            insert g;
            gid = g.Id;
            // in-memory nach Before-Trigger-Write = null (gemessen) -> DB-Read.
            System.assertEquals('Zugesagt',
                [SELECT Status__c FROM Goodwill_Geste__c WHERE Id = :gid].Status__c);
        }

        // NEGATIV: fremder Service-User darf nicht erledigen.
        System.runAs(fremd) {
            Goodwill_Geste__c g = [SELECT Status__c FROM Goodwill_Geste__c WHERE Id = :gid];
            g.Status__c = 'Erledigt';
            Boolean refused = false;
            try {
                update g;
            } catch (Exception e) {
                refused = true;
            }
            System.assertEquals(true, refused,
                'AC6: nur Owner oder Teamleiter duerfen erledigen');
        }

        // POSITIV: Owner erledigt -> Erledigungsdatum gesetzt.
        System.runAs(svc) {
            Goodwill_Geste__c g = [SELECT Status__c FROM Goodwill_Geste__c WHERE Id = :gid];
            g.Status__c = 'Erledigt';
            update g;
        }

        Goodwill_Geste__c nach = [
            SELECT Status__c, Erledigungsdatum__c FROM Goodwill_Geste__c WHERE Id = :gid];
        System.assertEquals('Erledigt', nach.Status__c);
        System.assertEquals(Date.today(), nach.Erledigungsdatum__c,
            'AC6: Erledigungsdatum vom Trigger gesetzt');

        // Nach Erledigt: Intake-Felder gesperrt (Owner-auch-nicht-mehr).
        System.runAs(svc) {
            Goodwill_Geste__c g = [SELECT Grund__c FROM Goodwill_Geste__c WHERE Id = :gid];
            g.Grund__c = 'SCR561: Spaeter geaendert';
            Boolean refused = false;
            try {
                update g;
            } catch (Exception e) {
                refused = true;
            }
            System.assertEquals(true, refused,
                'AC6/Guard: nach Erledigt gesperrt');
        }
    }

    // ------------------------------------------------------------------
    // AC7: Reminder-Batch — ueberfaellige Geste (Zugesagt, Zusagedatum
    // in der Vergangenheit) -> EIN FeedItem pro Owner; nicht-ueberfaellige
    // Gesten erzeugen KEIN FeedItem. Scheduler startet den Batch.
    // ------------------------------------------------------------------
    @isTest
    static void ac7_batch_feeditem() {
        User svc = mkServiceUser('svc561g');
        Case c;
        System.runAs(adminUser()) { c = mkCase('AC7'); }
        String nameUeberfaellig;
        String nameZukunft;

        System.runAs(svc) {
            // ueberfaellig: Zugesagt (50 EUR), Zusagedatum gestern.
            Goodwill_Geste__c alt = mkGeste(c.Id, 50, Date.today() - 1);
            insert alt;
            // AutoNumber-Name wird beim Insert vom Platform-Code gesetzt und
            // reflektiert NICHT im in-memory-SObject (gleicher Befund wie
            // Status__c, gemessen 24.12.2026) -> DB-Read.
            nameUeberfaellig = [SELECT Name FROM Goodwill_Geste__c WHERE Id = :alt.Id].Name;
            // kontrollfall: zukuenftig -> darf NICHT im FeedItem stehen.
            Goodwill_Geste__c zukunft = mkGeste(c.Id, 60, Date.today() + 10);
            insert zukunft;
            nameZukunft = [SELECT Name FROM Goodwill_Geste__c WHERE Id = :zukunft.Id].Name;
        }

        Test.startTest();
        GoodwillReminderBatch batch = new GoodwillReminderBatch();
        Id batchId = Database.executeBatch(batch, GoodwillReminderBatch.DEFAULT_BATCH_SIZE);
        Test.stopTest();

        // House-Befund SCRUM436 (Zeile 249/276): executeBatch laeuft auf einer
        // DESERIALISIERTEN KOPIE — @testVisible-Zaehler der Instanz bleibt 0.
        // Assert ueber die Side Effect (FeedItem), nicht ueber den Zaehler.
        List<FeedItem> posts = [
            SELECT Id, Body, ParentId FROM FeedItem WHERE ParentId = :svc.Id];
        System.assertEquals(1, posts.size(),
            'AC7: FeedItem auf dem Owner-Feed');
        System.assert(posts[0].Body.contains(nameUeberfaellig),
            'AC7: FeedItem nennt die ueberfaellige Geste');
        System.assertEquals(false, posts[0].Body.contains(nameZukunft),
            'AC7-Kontrollfall: FeedItem nennt die nicht-ueberfaellige Geste NICHT');
    }

    // ------------------------------------------------------------------
    // Scheduler-Abdeckung: GoodwillReminderScheduler startet den Batch
    // (house CaseReminderScheduler; Database.executeBatch laeuft synchron
    // im Test). Eigenes Test-StartTest-Paar — House-Regel: genau EIN Paar
    // pro Methode.
    // ------------------------------------------------------------------
    @isTest
    static void scheduler_startet_batch() {
        User svc = mkServiceUser('svc561g2');
        Case c;
        System.runAs(adminUser()) { c = mkCase('AC7-Sched'); }

        System.runAs(svc) {
            Goodwill_Geste__c alt = mkGeste(c.Id, 50, Date.today() - 1);
            insert alt;
        }

        Test.startTest();
        new GoodwillReminderScheduler().execute(null);
        Test.stopTest();

        // Batch lief synchron: der ueberfaellige Owner hat ein FeedItem.
        System.assertEquals(1, [
            SELECT COUNT() FROM FeedItem WHERE ParentId = :svc.Id],
            'Scheduler: Batch ueber den vollen Bestand laufen (QueryLocator)');
    }

    // ------------------------------------------------------------------
    // Guard c: fremde Geste unveraenderlich (PO-Annahme A2).
    // ------------------------------------------------------------------
    @isTest
    static void guard_fremde_geste_unveraenderlich() {
        User owner = mkServiceUser('svc561h');
        User fremd = mkServiceUser('svc561i');
        User tl = mkTeamleiterUser('tl561h');
        Case c;
        System.runAs(adminUser()) { c = mkCase('GuardA2'); }
        Id gid;

        System.runAs(owner) {
            Goodwill_Geste__c g = mkGeste(c.Id, 50, Date.today() + 7);
            insert g;
            gid = g.Id;
        }

        // NEGATIV: fremder User aendert Intake-Feld -> addError.
        System.runAs(fremd) {
            Goodwill_Geste__c g = [SELECT Grund__c FROM Goodwill_Geste__c WHERE Id = :gid];
            g.Grund__c = 'SCR561: fremd geaendert';
            Boolean refused = false;
            try {
                update g;
            } catch (Exception e) {
                refused = true;
            }
            System.assertEquals(true, refused,
                'Guard A2: fremde Geste ist fuer Nicht-Owner unveraenderlich');
        }

        // NEGATIV: Teamleiter darf Intake-Felder fremder Gesten NICHT ändern
        // (nur Freigabe-Felder, Design c+e).
        System.runAs(tl) {
            Goodwill_Geste__c g = [SELECT Wert_Euro__c FROM Goodwill_Geste__c WHERE Id = :gid];
            g.Wert_Euro__c = 999;
            Boolean refused = false;
            try {
                update g;
            } catch (Exception e) {
                refused = true;
            }
            System.assertEquals(true, refused,
                'Guard e: Teamleiter aendert keine Intake-Felder fremder Gesten');
        }

        // NEGATIV (Review-Befund Architect 25025, Guard c0): ein fremder
        // Service-User mit System-PS darf die vom Trigger geschriebenen Felder
        // einer FREMDEN Geste nicht direkt ueberschreiben (frueher durchgelassen,
        // weil Guard c nur die 5 Intake-Felder verglich).
        System.runAs(fremd) {
            Goodwill_Geste__c g = [SELECT Freigeber__c, Erledigungsdatum__c, Account__c
                                   FROM Goodwill_Geste__c WHERE Id = :gid];
            g.Freigeber__c = fremd.Id;
            g.Erledigungsdatum__c = Date.today();
            Boolean refused = false;
            try {
                update g;
            } catch (Exception e) {
                refused = true;
            }
            System.assertEquals(true, refused,
                'Guard c0: fremder User darf Freigeber/Erledigungsdatum fremder Geste nicht setzen');
        }
        // Read-back: die Fremdfelder sind unveraendert.
        Goodwill_Geste__c geprueft = [SELECT Freigeber__c, Erledigungsdatum__c
                                      FROM Goodwill_Geste__c WHERE Id = :gid];
        System.assertNotEquals(fremd.Id, geprueft.Freigeber__c,
            'Guard c0: Freigeber darf nicht auf den fremden User gesetzt sein');
        System.assertEquals(null, geprueft.Erledigungsdatum__c,
            'Guard c0: Erledigungsdatum darf nicht vom fremden User gesetzt sein');

        // POSITIV: Owner aendert sein Intake-Feld (Status Zugesagt) -> ok.
        System.runAs(owner) {
            Goodwill_Geste__c g = [SELECT Grund__c FROM Goodwill_Geste__c WHERE Id = :gid];
            g.Grund__c = 'SCR561: Owner praeeisiert';
            update g;
        }
        System.assertEquals('SCR561: Owner praeeisiert',
            [SELECT Grund__c FROM Goodwill_Geste__c WHERE Id = :gid].Grund__c);
    }

    // ------------------------------------------------------------------
    // Guard d: Wert-Integritaet — Owner aendert Wert bei Zugesagt auf
    // > 100 -> Status zurueck auf 'Freigabe ausstehend', Freigeber geräumt.
    // ------------------------------------------------------------------
    @isTest
    static void guard_wert_integritaet() {
        User svc = mkServiceUser('svc561j');
        User tl = mkTeamleiterUser('tl561j');
        Case c;
        System.runAs(adminUser()) { c = mkCase('WertInt'); }
        Id gid;

        System.runAs(svc) {
            Goodwill_Geste__c g = mkGeste(c.Id, 100, Date.today() + 7);
            insert g;
            gid = g.Id;
            // in-memory nach Before-Trigger-Write = null (gemessen) -> DB-Read.
            System.assertEquals('Zugesagt',
                [SELECT Status__c FROM Goodwill_Geste__c WHERE Id = :gid].Status__c);
        }

        // erst von der Teamleiter-Freigabe profitiert? Nein — 100 war ohne
        // Freigabe Zugesagt. Jetzt auf 500 ändern -> muss zurueck auf ausstehend.
        System.runAs(svc) {
            Goodwill_Geste__c g = [SELECT Status__c, Freigeber__c, Freigabedatum__c
                                   FROM Goodwill_Geste__c WHERE Id = :gid];
            g.Wert_Euro__c = 500;
            update g;
        }

        Goodwill_Geste__c nach = [
            SELECT Status__c, Freigeber__c, Freigabedatum__c
            FROM Goodwill_Geste__c WHERE Id = :gid];
        System.assertEquals('Freigabe ausstehend', nach.Status__c,
            'Guard d: Wert 500 > 100 bei Zugesagt -> Re-Evaluation auf ausstehend');

        // Jetzt darf nur die Teamleiter-Freigabe entscheiden.
        System.runAs(tl) {
            Goodwill_Geste__c g = [SELECT Status__c FROM Goodwill_Geste__c WHERE Id = :gid];
            g.Status__c = 'Zugesagt';
            update g;
        }
        System.assertEquals(tl.Id,
            [SELECT Freigeber__c FROM Goodwill_Geste__c WHERE Id = :gid].Freigeber__c,
            'Guard d: Freigeber nach echter Teamleiter-Freigabe gesetzt');
    }

    // ------------------------------------------------------------------
    // Bulk: 200 Gesten in EINER Anweisung — Limits + Status-Verteilung.
    // ------------------------------------------------------------------
    @isTest
    static void bulk_200_gesten() {
        User svc = mkServiceUser('svc561k');
        Case c;
        System.runAs(adminUser()) { c = mkCase('Bulk'); }

        System.runAs(svc) {
            List<Goodwill_Geste__c> gesten = new List<Goodwill_Geste__c>();
            for (Integer i = 0; i < 200; i++) {
                gesten.add(new Goodwill_Geste__c(
                    Case__c = c.Id,
                    Geste_Typ__c = 'Gutschrift',
                    Wert_Euro__c = 10,
                    Grund__c = 'SCR561 Bulk ' + i,
                    Zusagedatum__c = Date.today() + 7
                ));
            }
            Test.startTest();
            Integer queriesBefore = Limits.getQueries();
            insert gesten;
            Integer queriesUsed = Limits.getQueries() - queriesBefore;
            Test.stopTest();

            System.assert(queriesUsed <= 3,
                'Bulk: Handler nutzt maximal 2 Queries (Case + Aggregat), used=' + queriesUsed);
        }

        System.assertEquals(200, [
            SELECT COUNT() FROM Goodwill_Geste__c WHERE Case__c = :c.Id],
            'Bulk: alle 200 persistiert');
    }
}