/**
 * [SCRUM-560] SCRUM560FlsTest — AC7 Negativtest: ein Nutzer ohne
 * Permission Set kann die sechs Besuchsfelder weder sehen noch ändern.
 * NICHT without sharing (Haus-Shape SCRUM-555/529).
 *
 * Haus-Regeln (Memory SCRUM-442/529/555):
 * - User + PermissionSetAssignment in @testSetup (eigene Transaktion,
 *   house Cause E: MIXED_DML — Setup-DML nicht im Test-Savepoint);
 * - Describe-Reads INNERHALB von System.runAs, Asserts DRAUSSEN
 *   (Haus 509: describe spiegelt die FLS des laufenden Users);
 * - SOQL-Probe nur mit WITH USER_MODE im try (Haus 430/470: eine plain
 *   SOQL in runAs erzwingt KEINE Feld-FLS — der Probe-Lauf muss die
 *   USER_MODE-Klausel tragen, sonst kann der Test nicht fehlschlagen);
 * - PRECONDITION zuerst (Haus 472/515/529): der Standard User hat
 *   object-level Account-Zugriff, sonst waeren die Negativ-Asserts
 *   gruen aus dem FALSCHEN Grund (fehlendes Objekt-CRUD statt FLS).
 *
 * Positiver Gegenprobe-User traegt SCRUM560_Besuchsinformation: alle
 * sechs Felder R/E (Design) — Sichtbarkeit + Editierbarkeit + ein
 * USER_MODE-SELECT + ein ECHTER Edit im runAs-Kontext.
 */
@isTest
public with sharing class SCRUM560FlsTest {

    private static final List<Schema.SObjectField> FIELDS = new List<Schema.SObjectField>{
        Account.Besuch_Anmeldung_Erforderlich__c,
        Account.Besuch_Anmeldung_Ansprechpartner__c,
        Account.Besuch_Schutzausruestung_Erforderlich__c,
        Account.Besuch_Ankunftshinweis__c,
        Account.Besuch_Aenderung_Am__c,
        Account.Besuch_Aenderung_Von__c
    };
    private static final List<String> FIELD_NAMES = new List<String>{
        'Besuch_Anmeldung_Erforderlich__c',
        'Besuch_Anmeldung_Ansprechpartner__c',
        'Besuch_Schutzausruestung_Erforderlich__c',
        'Besuch_Ankunftshinweis__c',
        'Besuch_Aenderung_Am__c',
        'Besuch_Aenderung_Von__c'
    };

    @testSetup
    static void setup() {
        Profile p = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1];
        List<User> users = new List<User>();
        for (String role : new String[] { 'nopsl', 'withps' }) {
            String uname = 'scr560f_' + role + '@scr560f.example.invalid';
            users.add(new User(ProfileId = p.Id,
                LastName = 'SCR560F ' + role, Alias = ('s560f' + role).left(8),
                Email = uname, Username = uname,
                EmailEncodingKey = 'UTF-8', LanguageLocaleKey = 'en_US',
                LocaleSidKey = 'en_US', TimeZoneSidKey = 'America/Los_Angeles'));
        }
        insert users; // Setup-DML, eigene Transaktion (@testSetup)
        // LIKE ohne @ im Muster (test-hygiene-gate), Bind-Variable fuer die Adresse
        String withPsUname = 'scr560f_withps@scr560f.example.invalid';
        Id withPsId = [SELECT Id FROM User
                       WHERE Username = :withPsUname LIMIT 1].Id;
        PermissionSet ps = [SELECT Id FROM PermissionSet
                            WHERE Name = 'SCRUM560_Besuchsinformation' LIMIT 1];
        insert new PermissionSetAssignment(
            AssigneeId = withPsId, PermissionSetId = ps.Id); // Setup-DML
    }

    private static User fixtureUser(String role) {
        String uname = 'scr560f_' + role + '@scr560f.example.invalid';
        return [SELECT Id, Name FROM User WHERE Username = :uname LIMIT 1];
    }

    // ---------------------------------------------------------------- Negativ (AC7)

    @isTest
    static void fls_ohnePS_felderWederSichtbarNochAenderbar() {
        Boolean accountAccessible = false;
        Map<String, Boolean> accessible = new Map<String, Boolean>();
        Map<String, Boolean> updateable = new Map<String, Boolean>();
        Boolean selectThrew = false;

        System.runAs(fixtureUser('nopsl')) {
            // PRECONDITION (Haus 472/515/529): object-level Zugriff muss da sein,
            // sonst sind die Feld-Asserts gruen aus dem falschen Grund.
            accountAccessible = Account.SObjectType.getDescribe().isAccessible();
            for (Integer i = 0; i < FIELDS.size(); i++) {
                accessible.put(FIELD_NAMES.get(i), describeField(FIELDS.get(i)).isAccessible());
                updateable.put(FIELD_NAMES.get(i), describeField(FIELDS.get(i)).isUpdateable());
            }
            // SOQL-Probe MIT USER_MODE (Haus 430/470): ohne die Klausel
            // erzwingt eine plain SOQL keine Feld-FLS.
            try {
                List<Account> rows = [SELECT Besuch_Anmeldung_Erforderlich__c
                                      FROM Account WITH USER_MODE LIMIT 1];
            } catch (Exception e) {
                selectThrew = true;
            }
        }

        System.assert(accountAccessible,
            'PRECONDITION: Standard User hat Account-Objektzugriff — sonst '
            + 'sind die Negativ-Asserts gruen aus dem falschen Grund.');
        for (String f : FIELD_NAMES) {
            System.assertEquals(false, accessible.get(f),
                'AC7: ohne PS ist ' + f + ' NICHT sichtbar (isAccessible).');
            System.assertEquals(false, updateable.get(f),
                'AC7: ohne PS ist ' + f + ' NICHT aenderbar (isUpdateable).');
        }
        System.assert(selectThrew,
            'AC7: USER_MODE-SELECT auf Besuch_Anmeldung_Erforderlich__c ohne '
            + 'PS muss exception werfen.');
    }

    // ---------------------------------------------------------------- Positiv (Gegenprobe)

    @isTest
    static void fls_mitPS_felderSichtbarUndEditierbar() {
        Map<String, Boolean> accessible = new Map<String, Boolean>();
        Map<String, Boolean> updateable = new Map<String, Boolean>();
        Boolean selectOk = false;
        Boolean editOk = false;

        // Fixture-Record ausserhalb runAs angelegt (Test-Runner = Admin-CRUD)
        Account a = new Account(Name = 'SCR560 FLS Gegenprobe '
            + DateTime.now().getTime(), BillingCity = 'Berlin');
        insert a;

        User bu = fixtureUser('withps');
        System.runAs(bu) {
            for (Integer i = 0; i < FIELDS.size(); i++) {
                accessible.put(FIELD_NAMES.get(i), describeField(FIELDS.get(i)).isAccessible());
                updateable.put(FIELD_NAMES.get(i), describeField(FIELDS.get(i)).isUpdateable());
            }
            try {
                List<Account> rows = [SELECT Besuch_Anmeldung_Erforderlich__c
                                      FROM Account
                                      WHERE Id = :a.Id WITH USER_MODE];
                selectOk = (rows.size() == 1);
            } catch (Exception e) {
                selectOk = false;
            }
            // Echter Edit im User-Kontext (PS grantet editable=true auf allen
            // sechs Feldern, auch auf die Nachweis-Felder — Design ADR-3).
            try {
                update new Account(Id = a.Id,
                    Besuch_Ankunftshinweis__c = 'FLS-Gegenprobe OK');
                editOk = true;
            } catch (Exception e) {
                editOk = false;
            }
        }

        for (String f : FIELD_NAMES) {
            System.assertEquals(true, accessible.get(f),
                'Gegenprobe: mit PS ist ' + f + ' sichtbar.');
            System.assertEquals(true, updateable.get(f),
                'Gegenprobe: mit PS ist ' + f + ' editierbar (ADR-3: auch die '
                + 'Nachweis-Felder, Trigger schreibt im User-FLS-Kontext).');
        }
        System.assert(selectOk, 'Gegenprobe: USER_MODE-SELECT mit PS geht.');
        System.assert(editOk, 'Gegenprobe: Edit mit PS geht.');
    }

    // describe-Helper (Haus 529: Token-Describe): muss INNERHALB des
    // runAs-Kontexts aufgerufen werden — describe spiegelt die FLS des
    // laufenden Users.
    private static Schema.DescribeFieldResult describeField(Schema.SObjectField f) {
        return f.getDescribe();
    }
}