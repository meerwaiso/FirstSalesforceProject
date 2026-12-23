/**
 * [SCRUM-555] SCRUM555FlsTest — FLS-/Sharing-Negativtests (Haus-Shape
 * SCRUM-382/403/509/550). NICHT without sharing — Sharing-Enforcement gilt.
 *
 * Haus-Regeln (Memory SCRUM-442/555):
 * - User + PSA in @testSetup (eigene Transaktion, house Cause E: MIXED_DML),
 * - Business-DML/SOQL in runAs(PS-User),
 * - jede Testklasse, die neue Felder beruehrt, enthaelt System.runAs(,
 * - FLS-Asserts ueber getDescribe().isAccessible()/isUpdateable() im
 *   runAs-Kontext (Haus 509: describe spiegelt die FLS des laufenden Users;
 *   Apex-SOQL erzwingt keine FLS — ADR-6).
 *
 * Gemessen 2026-12-23: Standard-Profil hat 0 FieldPermissions-Zeilen —
 * Negativ-Asserts ohne PS sind erfuellbar (kein Profil-Auto-Grant).
 */
@isTest
public with sharing class SCRUM555FlsTest {

    @testSetup
    static void setup() {
        Profile p = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1];
        List<User> users = new List<User>();
        for (String role : new String[] { 'nopsl', 'read', 'set', 'rep1', 'owner1', 'other' }) {
            String uname = 'scr555f_' + role + '@scr555f.example.invalid';
            users.add(new User(ProfileId = p.Id, LastName = 'SCR555F ' + role,
                Alias = 's55' + role, Email = uname, Username = uname,
                EmailEncodingKey = 'UTF-8', LanguageLocaleKey = 'en_US',
                LocaleSidKey = 'en_US', TimeZoneSidKey = 'America/Los_Angeles'));
        }
        insert users;
        Map<String, Id> roleIds = new Map<String, Id>();
        for (User u : [SELECT Id, Username FROM User WHERE Username LIKE 'scr555f_%']) {
            roleIds.put(u.Username.substringBetween('scr555f_', '@'), u.Id);
        }
        Map<String, Id> psIds = new Map<String, Id>();
        for (PermissionSet ps : [SELECT Id, Name FROM PermissionSet
                                 WHERE Name LIKE 'SCRUM555%']) {
            psIds.put(ps.Name, ps.Id);
        }
        Map<String, String[]> grants = new Map<String, String[]> {
            'rep1'   => new String[] { 'SCRUM555_Referenz_Read', 'SCRUM555_Referenz_Set' },
            'owner1' => new String[] { 'SCRUM555_Referenz_Read', 'SCRUM555_Referenz_Set' },
            'other'  => new String[] { 'SCRUM555_Referenz_Read' },
            'read'   => new String[] { 'SCRUM555_Referenz_Read' },
            'set'    => new String[] { 'SCRUM555_Referenz_Set' }
            // 'nopsl' bewusst OHNE Permission Set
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
        String uname = 'scr555f_' + role + '@scr555f.example.invalid';
        return [SELECT Id, Name FROM User WHERE Username = :uname LIMIT 1];
    }

    // ---------------------------------------------------------------- FLS Negativ/Positiv

    @isTest
    static void fls_ohnePS_piIUndDiscoveryUnsichtbar() {
        Boolean piI = false;
        Boolean discovery = false;
        Boolean requestField = false;
        System.runAs(fixtureUser('nopsl')) {
            piI = Account.Ansprechpartner_Name__c.getDescribe().isAccessible();
            discovery = Account.Ist_Referenzkunde__c.getDescribe().isAccessible();
            requestField = Referenzanfrage__c.Status__c.getDescribe().isAccessible();
        }
        System.assertEquals(false, piI,
            'FLS: ohne PS ist Ansprechpartner-Name unsichtbar (ADR-6, PII).');
        System.assertEquals(false, discovery,
            'FLS: ohne PS ist Ist_Referenzkunde unsichtbar.');
        System.assertEquals(false, requestField,
            'FLS: ohne PS ist Referenzanfrage.Status unsichtbar.');
    }

    @isTest
    static void fls_readPS_discoverySichtbarPIINicht() {
        Boolean discovery = false;
        Boolean referenzart = false;
        Boolean zaehler = false;
        Boolean piIName = false;
        Boolean piITel = false;
        Boolean piIMail = false;
        System.runAs(fixtureUser('read')) {
            discovery = Account.Ist_Referenzkunde__c.getDescribe().isAccessible();
            referenzart = Account.Referenzart__c.getDescribe().isAccessible();
            zaehler = Account.Referenz_Nutzungen_Quartal__c.getDescribe().isAccessible();
            piIName = Account.Ansprechpartner_Name__c.getDescribe().isAccessible();
            piITel = Account.Ansprechpartner_Telefon__c.getDescribe().isAccessible();
            piIMail = Account.Ansprechpartner_Email__c.getDescribe().isAccessible();
        }
        System.assertEquals(true, discovery, 'Read-PS: Discovery-Sicht (AC4).');
        System.assertEquals(true, referenzart, 'Read-PS: Referenzart sichtbar.');
        System.assertEquals(true, zaehler, 'Read-PS: Quartalszaehler sichtbar (G4-Kontext).');
        System.assertEquals(false, piIName, 'ADR-6: Ansprechpartner-Name NICHT im Read-PS.');
        System.assertEquals(false, piITel, 'ADR-6: Ansprechpartner-Telefon NICHT im Read-PS.');
        System.assertEquals(false, piIMail, 'ADR-6: Ansprechpartner-Mail NICHT im Read-PS.');
    }

    @isTest
    static void fls_setPS_ansprechpartnerSichtbarUndEditierbar() {
        Boolean piIName = false;
        Boolean piIEditable = false;
        System.runAs(fixtureUser('set')) {
            piIName = Account.Ansprechpartner_Name__c.getDescribe().isAccessible();
            piIEditable = Account.Ansprechpartner_Name__c.getDescribe().isUpdateable();
        }
        System.assertEquals(true, piIName, 'Set-PS: Ansprechpartner sichtbar (Kontoinhaber).');
        System.assertEquals(true, piIEditable, 'Set-PS: Ansprechpartner editierbar.');
    }

    // ---------------------------------------------------------------- Sharing Negativ

    @isTest
    static void sharing_zweiterRepSiehtFremdeAnfrageNicht() {
        // Fixture: referenzmarkierter Account (Owner owner1), Rep1 fragt an
        Account a = new Account(Name = 'SCR555 SH base', Industry = 'Electronics',
                                OwnerId = fixtureUser('owner1').Id,
                                Ist_Referenzkunde__c = true,
                                Zustimmung_Gueltig_Bis__c = Date.today().addMonths(6));
        insert a;
        Opportunity o = new Opportunity(Name = 'SCR555 SH opp', AccountId = a.Id,
                                        StageName = 'Prospecting',
                                        CloseDate = Date.today().addMonths(3));
        insert o;
        System.runAs(fixtureUser('rep1')) {
            ReferenzanfrageService.createRequest(a.Id, o.Id);
        }

        // Zweiter, nicht beteiligter Rep (nur Read-PS, OWD Private, keine Shares)
        Integer fremdCount;
        System.runAs(fixtureUser('other')) {
            fremdCount = [SELECT COUNT() FROM Referenzanfrage__c];
        }
        System.assertEquals(0, fremdCount,
            'Sharing-Negativ: zweiter Rep sieht fremde Anfrage nicht (OWD Private).');

        // Kontoinhaber sieht sie (Edit-Share aus after-insert)
        Integer ownerCount;
        System.runAs(fixtureUser('owner1')) {
            ownerCount = [SELECT COUNT() FROM Referenzanfrage__c];
        }
        System.assertEquals(1, ownerCount, 'Sharing: Kontoinhaber hat Share auf die Anfrage.');

        // Requester sieht die eigene
        Integer repCount;
        System.runAs(fixtureUser('rep1')) {
            repCount = [SELECT COUNT() FROM Referenzanfrage__c];
        }
        System.assertEquals(1, repCount, 'Sharing: Requester owner seiner Anfrage.');
    }

    // ---------------------------------------------------------------- Systemfeld-Guard

    @isTest
    static void systemfeld_userEditBlocktTrotzFLS() {
        Account a = new Account(Name = 'SCR555 SYS2', Industry = 'Electronics',
                                OwnerId = fixtureUser('owner1').Id,
                                Ist_Referenzkunde__c = true,
                                Zustimmung_Gueltig_Bis__c = Date.today().addMonths(6));
        insert a;
        // Set-PS hat Edit-FLS auf Systemfelder — der Trigger-Guard bleibt
        // schaerfer als FLS (Haus 509/449: FLS grob, Guard fein)
        Exception caught = null;
        System.runAs(fixtureUser('set')) {
            try {
                update new Account(Id = a.Id, Referenz_Nutzungen_Quartal__c = 5);
            } catch (DmlException e) { caught = e; }
        }
        System.assert(caught != null && caught.getMessage().contains('systemgepflegt'),
            'Guard: User-Edit auf Systemfeld blockt — auch mit FLS (Anker-Liste).');
    }
}