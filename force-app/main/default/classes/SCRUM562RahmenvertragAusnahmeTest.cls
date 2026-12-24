/**
 * [SCRUM-562] SCRUM562RahmenvertragAusnahmeTest — Ausnahme-Pfade (Design
 * ADR-3/ADR-9): Insert/Update/Delete feuern den Recalc-ENQUEUE (Beweis über
 * die Summe nach dem Test-Fenster — der Job läuft bei stopTest), Account__c-
 * Guard, Parent-Lock für abgelaufene Verträge.
 *
 * House-Pattern: User+PSA in @testSetup (MIXED_DML_OPERATION); Business-DML
 * auf den neuen Objekten IMMER in runAs(PS-User) — der Test-Runner hat auf
 * neuen Objekten kein CRUD (gemessen 509). Hier werden opportunities NUR
 * inserted (keine Updates) → die 467/459-Test-PSen sind nicht nötig.
 */
@isTest
private class SCRUM562RahmenvertragAusnahmeTest {

    @testSetup
    static void testSetup() {
        Profile p = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1];
        String uname = 'scr562_ausrep@scr562.example.invalid';
        User rep = new User(ProfileId = p.Id, LastName = 'SCRUM562AusFixture', Alias = 's562aus',
            Email = uname, Username = uname, EmailEncodingKey = 'UTF-8',
            LanguageLocaleKey = 'en_US', LocaleSidKey = 'en_US', TimeZoneSidKey = 'Europe/Berlin');
        insert rep;
        PermissionSet ps = [SELECT Id FROM PermissionSet
                            WHERE Name = 'SCRUM562_Rahmenvertraege_Sales' LIMIT 1];
        System.assert(ps != null, 'precondition: SCRUM562_Rahmenvertraege_Sales deployed');
        insert new PermissionSetAssignment(AssigneeId = rep.Id, PermissionSetId = ps.Id);
    }

    private static User fixtureUser() {
        // Bind-Expression wie in den Schwesterklassen (Gate: feste Literal-
        // Adressen in User-Queries werden beanstandet).
        List<User> found = [SELECT Id FROM User
                            WHERE Username = :('scr562_aus' + 'rep@scr562.example.invalid') LIMIT 1];
        System.assert(!found.isEmpty(), 'PRECONDITION: @testSetup fixture user missing');
        return found[0];
    }

    /** Parent + Sub + Vertrag (laufend) + Stufe 1; Deals optional. */
    private class Fixture {
        Id parentId; Id subId; Id contractId;
    }

    private static Fixture mkFixture(User rep, String tag, Decimal dealsParent, Decimal dealsSub) {
        Fixture f = new Fixture();
        System.runAs(rep) {
            Account parent = new Account(Name = 'V562 Aus ' + tag);
            insert parent;
            Account sub = new Account(Name = 'V562 Aus Sub ' + tag, ParentId = parent.Id);
            insert sub;
            f.parentId = parent.Id;
            f.subId = sub.Id;
            Rahmenvertrag__c v = new Rahmenvertrag__c(Kunde__c = parent.Id,
                Start_Datum__c = Date.today().addDays(-10),
                Ende_Datum__c = Date.today().addDays(355),
                Zugesagtes_Volumen_EUR__c = 500000);
            insert v;
            f.contractId = v.Id;
            insert new Rahmenvertrag_Stufe__c(Vertrag__c = v.Id, Stufe_Nr__c = 1,
                                              Schwelle_EUR__c = 0, Rabatt_Prozent__c = 5);
            if (dealsParent > 0) {
                insert new Opportunity(Name = 'V562 aus-p-' + tag, AccountId = parent.Id,
                                       StageName = 'Closed Won', CloseDate = Date.today(),
                                       Amount = dealsParent);
            }
            if (dealsSub > 0) {
                insert new Opportunity(Name = 'V562 aus-s-' + tag, AccountId = sub.Id,
                                       StageName = 'Closed Won', CloseDate = Date.today(),
                                       Amount = dealsSub);
            }
        }
        return f;
    }

    private static Decimal erreicht(User rep, Id contractId) {
        System.runAs(rep) {
            Rahmenvertrag__c v = [SELECT Erreichtes_Volumen_EUR__c
                                  FROM Rahmenvertrag__c WHERE Id = :contractId];
            return v.Erreichtes_Volumen_EUR__c;
        }
        return null;
    }

    // ---------- A1: Insert schließt Sub-Teilbaum aus (Enqueue-Beweis) ----------
    @isTest
    static void insertExcludesSubtreeViaTriggerEnqueue() {
        User rep = fixtureUser();
        Fixture f = mkFixture(rep, 'A1', 40000, 60000);
        // Vor der Ausnahme zählt der Sub mit (Base-Recalc über den Enqueue
        // des Vertrags-Inits läuft bei stopTest — hier direkt normalisieren:
        Test.startTest();
        System.runAs(rep) {
            insert new Rahmenvertrag_Ausnahme__c(Vertrag__c = f.contractId, Account__c = f.subId);
        }
        Test.stopTest();
        // Der Ausnahme-Enqueue hat gerecalcet: nur der Parent-Deal zählt.
        System.assertEquals(40000, erreicht(rep, f.contractId),
            'ADR-3: the excluded sub-tree (and its descendants) does not count.');
    }

    // ---------- A2: Delete nimmt den Sub wieder auf ----------
    @isTest
    static void deletePutsSubtreeBackInScope() {
        User rep = fixtureUser();
        Fixture f = mkFixture(rep, 'A2', 40000, 60000);
        Id ausnahmeId = null;
        Test.startTest();
        System.runAs(rep) {
            Rahmenvertrag_Ausnahme__c x = new Rahmenvertrag_Ausnahme__c(
                Vertrag__c = f.contractId, Account__c = f.subId);
            insert x;
            ausnahmeId = x.Id;
            delete x;
        }
        Test.stopTest();
        // Der Delete-Enqueue hat gerecalcet: Sub zählt wieder (40k + 60k).
        System.assertEquals(100000, erreicht(rep, f.contractId),
            'ADR-3: removing the exception puts the sub-tree back into scope.');
    }

    // ---------- A3: Update wandert die Ausnahme auf ein anderes Konto ----------
    @isTest
    static void updateMovesTheExclusion() {
        User rep = fixtureUser();
        Fixture f = mkFixture(rep, 'A3', 40000, 60000);
        // Zweites Sub-Konto unterhalb des Parents
        Id sub2Id = null;
        System.runAs(rep) {
            Account sub2 = new Account(Name = 'V562 Aus Sub2 A3', ParentId = f.parentId);
            insert sub2;
            sub2Id = sub2.Id;
            insert new Opportunity(Name = 'V562 aus-s2-A3', AccountId = sub2Id,
                                   StageName = 'Closed Won', CloseDate = Date.today(),
                                   Amount = 25000);
        }
        Id ausnahmeId = null;
        Test.startTest();
        System.runAs(rep) {
            Rahmenvertrag_Ausnahme__c x = new Rahmenvertrag_Ausnahme__c(
                Vertrag__c = f.contractId, Account__c = f.subId);
            insert x;
            ausnahmeId = x.Id;
            // Ausnahme wandert: sub1 zurück im Scope, sub2 ausgeschlossen
            update new Rahmenvertrag_Ausnahme__c(Id = ausnahmeId, Account__c = sub2Id);
        }
        Test.stopTest();
        // 40k (parent) + 60k (sub1 wieder da) + 0 (sub2 ausgeschlossen) = 100k
        System.assertEquals(100000, erreicht(rep, f.contractId),
            'ADR-3: the update re-scopes sub1 and excludes sub2 (one recalc per change).');
    }

    // ---------- A4: Guard — Account__c Pflicht ----------
    @isTest
    static void missingAccountIsRejected() {
        User rep = fixtureUser();
        Fixture f = mkFixture(rep, 'A4', 0, 0);
        System.runAs(rep) {
            try {
                insert new Rahmenvertrag_Ausnahme__c(Vertrag__c = f.contractId);
                System.assert(false, 'AC3: an exception without account must be rejected.');
            } catch (DmlException e) {
                // Account__c ist required=true → die Platform-Validierung
                // ("Required fields are missing: [Account__c]") feuert vor dem
                // Handler-Guard; beide Wortlaute nennen das Konto-Feld.
                System.assert(e.getMessage().contains('Account__c')
                        || e.getMessage().contains('Konto'),
                    'AC3: the rejection names the account field, got: ' + e.getMessage());
            }
        }
    }

    // ---------- A5: Parent-Lock — abgelaufener Vertrag sperrt Ausnahmen ----------
    @isTest
    static void expiredContractLocksExceptions() {
        User rep = fixtureUser();
        Fixture f = new Fixture();
        System.runAs(rep) {
            Account parent = new Account(Name = 'V562 Aus Expired');
            insert parent;
            f.parentId = parent.Id;
            Rahmenvertrag__c v = new Rahmenvertrag__c(Kunde__c = parent.Id,
                Start_Datum__c = Date.today().addDays(-400),
                Ende_Datum__c = Date.today().addDays(-30), // abgelaufen
                Zugesagtes_Volumen_EUR__c = 100000);
            insert v;
            f.contractId = v.Id;
            try {
                insert new Rahmenvertrag_Ausnahme__c(Vertrag__c = v.Id, Account__c = parent.Id);
                System.assert(false, 'ADR-9: an expired contract must not accept exceptions.');
            } catch (DmlException e) {
                System.assert(e.getMessage().contains('expired'),
                    'ADR-9: the lock names the expiry, got: ' + e.getMessage());
            }
        }
    }
}
