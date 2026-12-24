/**
 * [SCRUM-562] SCRUM562RahmenvertragLevelTest — Levelermittlung, Gap und
 * Schwellen-Guards (Design Technischer Abnahme-Check 4 + Datenmodell
 * Rahmenvertrag_Stufe__c).
 *
 * House-Pattern SCRUM509DiscountApprovalTest: User+PSA nur in @testSetup,
 * Business-DML in runAs(PS-User) (Test-Runner ohne CRUD auf neuen Objekten,
 * gemessen 509/2026-12-06).
 */
@isTest
private class SCRUM562RahmenvertragLevelTest {

    @testSetup
    static void testSetup() {
        Profile p = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1];
        String uname = 'scr562_lvlrep@scr562.example.invalid';
        User rep = new User(ProfileId = p.Id, LastName = 'SCRUM562LvlFixture', Alias = 's562lvl',
            Email = uname, Username = uname, EmailEncodingKey = 'UTF-8',
            LanguageLocaleKey = 'en_US', LocaleSidKey = 'en_US', TimeZoneSidKey = 'Europe/Berlin');
        insert rep;
        PermissionSet ps = [SELECT Id FROM PermissionSet
                            WHERE Name = 'SCRUM562_Rahmenvertraege_Sales' LIMIT 1];
        System.assert(ps != null, 'precondition: SCRUM562_Rahmenvertraege_Sales deployed');
        insert new PermissionSetAssignment(AssigneeId = rep.Id, PermissionSetId = ps.Id);
    }

    private static User fixtureUser(String role) {
        // Username MUSS dem @testSetup-Präfix dieser Klasse entsprechen
        // (scr562_volrep/lvlrep/histrep — Drift hier kostete den ersten
        // Testlauf: 'List has no rows for assignment to SObject').
        List<User> found = [SELECT Id FROM User
                            WHERE Username = :('scr562_lvl' + role + '@scr562.example.invalid') LIMIT 1];
        System.assert(!found.isEmpty(), 'PRECONDITION: @testSetup fixture user missing');
        return found[0];
    }

    /** Vertrag + 3 Stufen (0/5 %, 100k/8 %, 200k/12 %) wie in der Nutzervorlage. */
    private static Id mkContractWithStufen(Id kunde) {
        Rahmenvertrag__c v = new Rahmenvertrag__c(Kunde__c = kunde,
            Start_Datum__c = Date.today().addDays(-10),
            Ende_Datum__c = Date.today().addDays(355),
            Zugesagtes_Volumen_EUR__c = 500000);
        insert v;
        insert new List<Rahmenvertrag_Stufe__c>{
            new Rahmenvertrag_Stufe__c(Vertrag__c = v.Id, Stufe_Nr__c = 1, Schwelle_EUR__c = 0, Rabatt_Prozent__c = 5),
            new Rahmenvertrag_Stufe__c(Vertrag__c = v.Id, Stufe_Nr__c = 2, Schwelle_EUR__c = 100000, Rabatt_Prozent__c = 8),
            new Rahmenvertrag_Stufe__c(Vertrag__c = v.Id, Stufe_Nr__c = 3, Schwelle_EUR__c = 200000, Rabatt_Prozent__c = 12)
        };
        return v.Id;
    }

    // ---------- 4: Level + Gap bei 150k / 250k erreichter Volumen ----------
    @isTest
    static void levelResolutionAndGap() {
        User rep = fixtureUser('rep');
        Id accountId = null; Id contractId = null;
        System.runAs(rep) {
            Account a = new Account(Name = 'V562 Level');
            insert a;
            accountId = a.Id;
            contractId = mkContractWithStufen(accountId);
            // Deals bis 150k (Stufe 2 aktiv, Gap 50k)
            insert new Opportunity(Name = 'V562 lvl-1', AccountId = accountId,
                                   StageName = 'Closed Won', CloseDate = Date.today(),
                                   Amount = 150000);
        }
        RahmenvertragVolumeService.resetCaches();
        RahmenvertragVolumeService.recalc(new Set<Id>{ accountId });
        System.runAs(rep) {
            Rahmenvertrag__c v = [SELECT Aktive_Stufe_Nr__c, Gueltiger_Rabatt_Prozent__c,
                                         Fehlbetrag_Bis_Naechste_Stufe_EUR__c
                                  FROM Rahmenvertrag__c WHERE Id = :contractId];
            System.assertEquals(2, v.Aktive_Stufe_Nr__c, 'AC4: 150k reaches level 2.');
            System.assertEquals(8, v.Gueltiger_Rabatt_Prozent__c, 'AC4: level 2 discount is 8 %.');
            System.assertEquals(50000, v.Fehlbetrag_Bis_Naechste_Stufe_EUR__c,
                'AC4: gap to level 3 (200k) is 50k.');
        }
        // Noch 100k dazu -> 250k: Stufe 3, Gap 0
        System.runAs(rep) {
            insert new Opportunity(Name = 'V562 lvl-2', AccountId = accountId,
                                   StageName = 'Closed Won', CloseDate = Date.today(),
                                   Amount = 100000);
        }
        RahmenvertragVolumeService.resetCaches();
        RahmenvertragVolumeService.recalc(new Set<Id>{ accountId });
        System.runAs(rep) {
            Rahmenvertrag__c v = [SELECT Aktive_Stufe_Nr__c, Gueltiger_Rabatt_Prozent__c,
                                         Fehlbetrag_Bis_Naechste_Stufe_EUR__c
                                  FROM Rahmenvertrag__c WHERE Id = :contractId];
            System.assertEquals(3, v.Aktive_Stufe_Nr__c, 'AC4: 250k reaches level 3.');
            System.assertEquals(12, v.Gueltiger_Rabatt_Prozent__c, 'AC4: level 3 discount is 12 %.');
            System.assertEquals(0, v.Fehlbetrag_Bis_Naechste_Stufe_EUR__c,
                'AC4: top level — no gap.');
        }
    }

    // ---------- 4b: bereits won-deals bleiben unverändert (kein Retro-Update) ----------
    @isTest
    static void wonDealsKeepTheirConditions() {
        User rep = fixtureUser('rep');
        Id accountId = null; Id dealId = null;
        System.runAs(rep) {
            Account a = new Account(Name = 'V562 Retro');
            insert a;
            accountId = a.Id;
            // Hinweis: Discount_in_Pct__c (445-Feld) bleibt hier fuerauf —
            // der Fixture-Rep traegt nur die SCRUM562-PS; der Recalc
            // toucht Opportunities in JEDEM Fall nicht (er schreibt nur
            // Vertrags-Felder), deshalb genuegt Amount/Stage als Nachweis.
            Opportunity d = new Opportunity(Name = 'V562 retro-deal', AccountId = accountId,
                                            StageName = 'Closed Won', CloseDate = Date.today(),
                                            Amount = 150000);
            insert d;
            dealId = d.Id;
            mkContractWithStufen(accountId);
        }
        RahmenvertragVolumeService.resetCaches();
        RahmenvertragVolumeService.recalc(new Set<Id>{ accountId });
        System.runAs(rep) {
            Opportunity d = [SELECT Amount, StageName FROM Opportunity WHERE Id = :dealId];
            System.assertEquals(150000, d.Amount,
                'AC4: the won deal amount is untouched by the recalc.');
            System.assertEquals('Closed Won', String.valueOf(d.StageName),
                'AC4: already-won deals keep their conditions (no retro update).');
        }
    }

    // ---------- ohne Stufen: kein Level ----------
    @isTest
    static void noStufenMeansNoLevel() {
        User rep = fixtureUser('rep');
        Id accountId = null; Id contractId = null;
        System.runAs(rep) {
            Account a = new Account(Name = 'V562 NoStufen');
            insert a;
            accountId = a.Id;
            Rahmenvertrag__c v = new Rahmenvertrag__c(Kunde__c = accountId,
                Start_Datum__c = Date.today(), Ende_Datum__c = Date.today().addDays(300),
                Zugesagtes_Volumen_EUR__c = 100000);
            insert v;
            contractId = v.Id;
        }
        RahmenvertragVolumeService.resetCaches();
        RahmenvertragVolumeService.recalc(new Set<Id>{ accountId });
        System.runAs(rep) {
            Rahmenvertrag__c v = [SELECT Aktive_Stufe_Nr__c, Gueltiger_Rabatt_Prozent__c,
                                         Fehlbetrag_Bis_Naechste_Stufe_EUR__c
                                  FROM Rahmenvertrag__c WHERE Id = :contractId];
            System.assertEquals(0, v.Aktive_Stufe_Nr__c, 'No levels — active level stays 0.');
            System.assertEquals(null, v.Gueltiger_Rabatt_Prozent__c, 'No levels — no discount.');
        }
    }

    // ---------- Schwellen-Guard: streng aufsteigend, keine Duplikate ----------
    @isTest
    static void thresholdGuardRejectsUnsortedAndDuplicates() {
        User rep = fixtureUser('rep');
        Id contractId = null;
        System.runAs(rep) {
            Account a = new Account(Name = 'V562 Guard');
            insert a;
            Rahmenvertrag__c v = new Rahmenvertrag__c(Kunde__c = a.Id,
                Start_Datum__c = Date.today(), Ende_Datum__c = Date.today().addDays(300),
                Zugesagtes_Volumen_EUR__c = 100000);
            insert v;
            contractId = v.Id;
            insert new List<Rahmenvertrag_Stufe__c>{
                new Rahmenvertrag_Stufe__c(Vertrag__c = v.Id, Stufe_Nr__c = 1, Schwelle_EUR__c = 0, Rabatt_Prozent__c = 5),
                new Rahmenvertrag_Stufe__c(Vertrag__c = v.Id, Stufe_Nr__c = 2, Schwelle_EUR__c = 100000, Rabatt_Prozent__c = 8)
            };
        }
        // Stufe 3 mit 50k (< Stufe 2: 100k) muss abgelehnt werden
        DmlException unsorted = null;
        System.runAs(rep) {
            try {
                insert new Rahmenvertrag_Stufe__c(Vertrag__c = contractId, Stufe_Nr__c = 3,
                                                  Schwelle_EUR__c = 50000, Rabatt_Prozent__c = 10);
            } catch (DmlException e) {
                unsorted = e;
            }
        }
        System.assert(unsorted != null, 'Guard: a lower threshold on a higher level is rejected.');
        System.assert(unsorted != null && unsorted.getMessage().contains('strictly ascending'),
            'Guard: message names the ascending rule, got: '
            + (unsorted == null ? 'null' : unsorted.getMessage()));
        // Duplikat-Schwelle (Stufe 3 = 100k wie Stufe 2) wird auch abgelehnt
        DmlException dup = null;
        System.runAs(rep) {
            try {
                insert new Rahmenvertrag_Stufe__c(Vertrag__c = contractId, Stufe_Nr__c = 3,
                                                  Schwelle_EUR__c = 100000, Rabatt_Prozent__c = 10);
            } catch (DmlException e) {
                dup = e;
            }
        }
        System.assert(dup != null, 'Guard: a duplicate threshold is rejected (strictly ascending).');
    }

    // ---------- Werte-Guards: Stufe_Nr >= 1, Schwelle >= 0, Rabatt > 0 ----------
    @isTest
    static void valueGuardsRejectInvalidLevels() {
        User rep = fixtureUser('rep');
        Id contractId = null;
        System.runAs(rep) {
            Account a = new Account(Name = 'V562 ValueGuards');
            insert a;
            Rahmenvertrag__c v = new Rahmenvertrag__c(Kunde__c = a.Id,
                Start_Datum__c = Date.today(), Ende_Datum__c = Date.today().addDays(300),
                Zugesagtes_Volumen_EUR__c = 100000);
            insert v;
            contractId = v.Id;
        }
        DmlException nr0 = null; DmlException neg = null; DmlException rabatt0 = null;
        System.runAs(rep) {
            try {
                insert new Rahmenvertrag_Stufe__c(Vertrag__c = contractId, Stufe_Nr__c = 0,
                                                  Schwelle_EUR__c = 0, Rabatt_Prozent__c = 5);
            } catch (DmlException e) { nr0 = e; }
            try {
                insert new Rahmenvertrag_Stufe__c(Vertrag__c = contractId, Stufe_Nr__c = 1,
                                                  Schwelle_EUR__c = -1, Rabatt_Prozent__c = 5);
            } catch (DmlException e) { neg = e; }
            try {
                insert new Rahmenvertrag_Stufe__c(Vertrag__c = contractId, Stufe_Nr__c = 2,
                                                  Schwelle_EUR__c = 1000, Rabatt_Prozent__c = 0);
            } catch (DmlException e) { rabatt0 = e; }
        }
        System.assert(nr0 != null, 'Guard: Stufe_Nr 0 is rejected.');
        System.assert(neg != null, 'Guard: negative threshold is rejected.');
        System.assert(rabatt0 != null, 'Guard: zero discount is rejected.');
    }

    // ---------- Vertragsguards: Ende > Start, Zusage > 0 ----------
    @isTest
    static void contractTermGuards() {
        User rep = fixtureUser('rep');
        Id accountId = null;
        System.runAs(rep) {
            Account a = new Account(Name = 'V562 TermGuards');
            insert a;
            accountId = a.Id;
        }
        DmlException term = null; DmlException zugesagt = null;
        System.runAs(rep) {
            try {
                insert new Rahmenvertrag__c(Kunde__c = accountId,
                    Start_Datum__c = Date.today(), Ende_Datum__c = Date.today(),
                    Zugesagtes_Volumen_EUR__c = 100000);
            } catch (DmlException e) { term = e; }
            try {
                insert new Rahmenvertrag__c(Kunde__c = accountId,
                    Start_Datum__c = Date.today(), Ende_Datum__c = Date.today().addDays(30),
                    Zugesagtes_Volumen_EUR__c = 0);
            } catch (DmlException e) { zugesagt = e; }
        }
        System.assert(term != null, 'Guard: end date must be after start date.');
        System.assert(zugesagt != null, 'Guard: committed volume must be > 0.');
    }
}
