/**
 * [SCRUM-560] AccountVisitInfoTest — AC2 (Pflichtregel), AC3 (Nachweis bei
 * Änderung), AC4 (fremde Änderungen lassen Nachweis unverändert), AC6
 * (leerer Insert → leerer Nachweis), Guard („niemals manuell“, Haus 449)
 * und Bulk 200.
 *
 * Haus-Shape SCRUM-555/529:
 * - User + PermissionSetAssignment in @testSetup (eigene Transaktion,
 *   house Cause E: MIXED_DML — Setup-DML nicht im Test-Savepoint);
 * - Business-DML/SOQL INNERHALB von System.runAs(businessUser)
 *   (fls-gate Check C + Trigger schreibt im User-FLS-Kontext, Haus 505);
 * - Describe/DML-Asserts außerhalb des runAs-Blocks captured.
 *
 * Der Business-User trägt SCRUM560_Besuchsinformation: alle sechs Felder
 * R/E — der Trigger-DML läuft in seinem FLS-Modus (Design ADR-3).
 *
 * Fixture-Sicherheit (Haus 526): Namen UND Cities variiert — Prod-Drift
 * hat模糊 Duplicate Rules, Test-Org allein ist kein Beweis.
 */
@isTest
public with sharing class AccountVisitInfoTest {

    private static final String[] CITIES = new String[] {
        'Berlin', 'Hamburg', 'Muenchen', 'Köln', 'Leipzig', 'Dresden'
    };

    @testSetup
    static void setup() {
        Profile p = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1];
        User u = new User(ProfileId = p.Id, FirstName = 'Besuch',
            LastName = 'SCR560Test', Alias = 's560bt',
            Email = 'scr560bt@scr560f.example.invalid',
            Username = 'scr560bt@scr560f.example.invalid',
            EmailEncodingKey = 'UTF-8', LanguageLocaleKey = 'en_US',
            LocaleSidKey = 'en_US', TimeZoneSidKey = 'America/Los_Angeles');
        insert u; // Setup-DML, eigene Transaktion (@testSetup)
        PermissionSet ps = [SELECT Id FROM PermissionSet
                            WHERE Name = 'SCRUM560_Besuchsinformation' LIMIT 1];
        insert new PermissionSetAssignment(
            AssigneeId = u.Id, PermissionSetId = ps.Id); // Setup-DML
    }

    private static User businessUser() {
        // Bind-Variable statt fixer Adresse im WHERE (test-hygiene-gate:
        // 'Username = ...@...' existiert nur in einer Org)
        String uname = 'scr560bt@scr560f.example.invalid';
        return [SELECT Id, Name FROM User WHERE Username = :uname LIMIT 1];
    }

    private static Account mkAccount(Integer i) {
        return new Account(
            Name = 'SCR560 Besuch ' + i + '_' + DateTime.now().getTime(),
            BillingCity = CITIES[Math.mod(i, CITIES.size())]);
    }

    // ---------------------------------------------------------------- AC3 + Insert-Pfad (ADR-4)

    @isTest
    static void ac3_updateBesuchsfeldSetztNachweis() {
        User bu = businessUser();
        Account a;
        List<Account> seed = new List<Account>{ mkAccount(1) };
        System.runAs(bu) { insert seed; a = seed[0]; }

        // Insert OHNE Besuchsfelder → Nachweis bleibt leer (AC6-Vorbedingung)
        Account check0 = [SELECT Besuch_Aenderung_Am__c, Besuch_Aenderung_Von__c
                          FROM Account WHERE Id = :a.Id];
        System.assertEquals(null, check0.Besuch_Aenderung_Am__c,
            'AC6: Insert ohne Besuchsinformation laesst den Nachweis leer.');

        // Update eines User-Felds → Nachweis = heute + RunningUser-Name (AC3)
        Account upd = new Account(Id = a.Id,
            Besuch_Ankunftshinweis__c = 'Parkplatz hinter dem Haus, reception rechts');
        System.runAs(bu) { update upd; }

        Account check = [SELECT Besuch_Aenderung_Am__c, Besuch_Aenderung_Von__c
                         FROM Account WHERE Id = :a.Id];
        System.assertEquals(Date.today(), check.Besuch_Aenderung_Am__c,
            'AC3: Aenderungsdatum = heute.');
        System.assertEquals(bu.Name, check.Besuch_Aenderung_Von__c,
            'AC3: Bearbeiter = Name des agierenden Users (Snapshot).');
    }

    @isTest
    static void insert_mitBesuchsinformationSetztNachweis() {
        User bu = businessUser();
        List<Account> seed = new List<Account>{
            new Account(Name = 'SCR560 Insert ' + DateTime.now().getTime(),
                BillingCity = 'Berlin',
                Besuch_Anmeldung_Erforderlich__c = true,
                Besuch_Anmeldung_Ansprechpartner__c = 'Faxtufl 030/1234')
        };
        System.runAs(bu) { insert seed; }

        Account check = [SELECT Besuch_Aenderung_Am__c, Besuch_Aenderung_Von__c
                         FROM Account WHERE Id = :seed[0].Id];
        System.assertEquals(Date.today(), check.Besuch_Aenderung_Am__c,
            'ADR-4: Insert-Pfad setzt den Nachweis, wenn Besuchsinformation '
            + 'mit angelegt wird.');
        System.assertEquals(bu.Name, check.Besuch_Aenderung_Von__c,
            'ADR-4: Insert-Pfad snapshotet den User-Namen.');
    }

    // ---------------------------------------------------------------- AC4

    @isTest
    static void ac4_fremdeFeldAenderungLaesstNachweisUnveraendert() {
        User bu = businessUser();
        List<Account> seed = new List<Account>{ mkAccount(2) };
        seed[0].Besuch_Schutzausruestung_Erforderlich__c = true;
        System.runAs(bu) { insert seed; }

        Account before = [SELECT Besuch_Aenderung_Am__c, Besuch_Aenderung_Von__c
                          FROM Account WHERE Id = :seed[0].Id];

        // Ausschliesslich andere Kundenfelder ändern (Name + Stadt)
        Account upd = new Account(Id = seed[0].Id,
            Name = 'SCR560 umbenannt ' + DateTime.now().getTime(),
            BillingCity = 'Wien');
        System.runAs(bu) { update upd; }

        Account after = [SELECT Besuch_Aenderung_Am__c, Besuch_Aenderung_Von__c
                         FROM Account WHERE Id = :seed[0].Id];
        System.assertEquals(before.Besuch_Aenderung_Am__c, after.Besuch_Aenderung_Am__c,
            'AC4: Datum bleibt unveraendert bei fremder Feldaenderung.');
        System.assertEquals(before.Besuch_Aenderung_Von__c, after.Besuch_Aenderung_Von__c,
            'AC4: Bearbeiter bleibt unveraendert bei fremder Feldaenderung.');
    }

    // ---------------------------------------------------------------- AC2 (Validierungsregel)

    @isTest
    static void ac2_anmeldungOhneAnsprechpartnerWirdAbgelehnt() {
        User bu = businessUser();
        List<Account> seed = new List<Account>{ mkAccount(3) };
        System.runAs(bu) { insert seed; }

        Account bad = new Account(Id = seed[0].Id,
            Besuch_Anmeldung_Erforderlich__c = true);
        // Ansprechpartner fehlt bewusst → VR muss ablehnen
        Boolean threw = false;
        String msg = null;
        try {
            System.runAs(bu) { update bad; }
        } catch (DmlException e) {
            threw = true;
            msg = e.getMessage();
        }
        System.assert(threw, 'AC2: Anmeldung ohne Ansprechpartner muss abgelehnt '
            + 'werden (DmlException).');
        System.assert(msg.contains('Ansprechpartner'),
            'AC2: Fehlermeldung nennt den Ansprechpartner. War: ' + msg);

        // Mit Ansprechpartner (+ Anmeldung) durch — staerkere Gegenprobe:
        // VR-Endstand erfuellt, Trigger setzt den Nachweis.
        Account good = new Account(Id = seed[0].Id,
            Besuch_Anmeldung_Erforderlich__c = true,
            Besuch_Anmeldung_Ansprechpartner__c = 'Empfang +49 30 1234');
        System.runAs(bu) { update good; }
        Account check = [SELECT Besuch_Anmeldung_Ansprechpartner__c,
                                Besuch_Aenderung_Am__c
                         FROM Account WHERE Id = :seed[0].Id];
        System.assertEquals('Empfang +49 30 1234',
            check.Besuch_Anmeldung_Ansprechpartner__c,
            'AC2-Gegenprobe: Mit Ansprechpartner speichert das Update.');
        System.assertNotEquals(null, check.Besuch_Aenderung_Am__c,
            'AC2-Gegenprobe: das durchgegangene Update setzt den Nachweis.');
    }

    // ---------------------------------------------------------------- Guard („niemals manuell“)

    @isTest
    static void guard_manuellerNachweisEditWirdAbgelehnt() {
        User bu = businessUser();
        List<Account> seed = new List<Account>{ mkAccount(4) };
        seed[0].Besuch_Ankunftshinweis__c = 'Haupteingang, Portier zuerst';
        System.runAs(bu) { insert seed; }

        // Nur das Systemfeld ändern, KEIN User-Feld → Guard muss feuern
        Account sneaky = new Account(Id = seed[0].Id,
            Besuch_Aenderung_Von__c = 'Jemand Anders');
        Boolean threw = false;
        String msg = null;
        try {
            System.runAs(bu) { update sneaky; }
        } catch (DmlException e) {
            threw = true;
            msg = e.getMessage();
        }
        System.assert(threw, 'Guard: manueller Nachweis-Edit ohne Input-Änderung '
            + 'muss abgelehnt werden.');
        System.assert(msg.contains('systemseitig'),
            'Guard-Meldung nennt systemseitige Führung. War: ' + msg);

        Account unchanged = [SELECT Besuch_Aenderung_Von__c
                             FROM Account WHERE Id = :seed[0].Id];
        System.assertNotEquals('Jemand Anders', unchanged.Besuch_Aenderung_Von__c,
            'Guard: der geschützte Wert darf nicht durchgesetzt sein.');
    }

    // ---------------------------------------------------------------- Bulk 200

    @isTest
    static void bulk_200AccountsEinUpdateSetztAlleNachweise() {
        User bu = businessUser();
        List<Account> seed = new List<Account>();
        for (Integer i = 0; i < 200; i++) {
            seed.add(mkAccount(100 + i));
        }
        // EIN Bulk-Insert (Haus-Lehre: getrennte Inserts = getrennte
        // Trigger-Invocations)
        System.runAs(bu) { insert seed; }

        List<Account> batch = [SELECT Id FROM Account WHERE Id IN :seed];
        for (Account a : batch) {
            a.Besuch_Schutzausruestung_Erforderlich__c = true;
        }
        System.runAs(bu) { update batch; }

        List<Account> checked = [SELECT Besuch_Aenderung_Am__c,
                                        Besuch_Aenderung_Von__c
                                 FROM Account WHERE Id IN :seed];
        System.assertEquals(200, checked.size(), 'Bulk: alle 200 Records gelesen.');
        Integer withAudit = 0;
        for (Account a : checked) {
            if (a.Besuch_Aenderung_Am__c == Date.today()
                    && a.Besuch_Aenderung_Von__c == bu.Name) {
                withAudit++;
            }
        }
        System.assertEquals(200, withAudit,
            'Bulk: 200 Accounts in einem Update — alle 200 Nachweise gesetzt.');
    }
}