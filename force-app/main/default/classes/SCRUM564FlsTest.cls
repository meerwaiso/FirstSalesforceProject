/**
 * SCRUM-564 TAC5 (Design-Testkarte): AC15 — negative access. Rolle = PS-
 * Mitgliedschaft (ADR-3). Beschreibt- und Guard-Prüfungen laufen unter runAs
 * (Haus-Befund 430/470: try/catch-Flag-Probes sind nicht falsifizierbar —
 * getDescribe().isCreateable()/isUpdateable() unter runAs ist der Massstab).
 *
 * Setup eigens (ROLE_TAG 'FLS'): Qm, Sales, Svc und Ro (nur Recall_Read, kein
 * Entry-PS) — Ro ist der Negative-Test für "kein Entry-PS => kein Create".
 *
 * @author developer-agent
 * @date 2026-12-25
 */
@isTest
public with sharing class SCRUM564FlsTest {

    private static final String ROLE_TAG = 'FLS';
    private static final String[] CITIES = new String[] { 'Berlin', 'Hamburg', 'Muenchen', 'Köln', 'Leipzig', 'Dresden' };

    @testSetup
    static void setup() {
        Profile p = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1];
        List<User> users = new List<User>();
        for (String role : new List<String>{ 'Qm', 'Sales', 'Svc', 'Ro' }) {
            String r = role.toLowerCase();
            users.add(new User(ProfileId = p.Id, FirstName = 'Recall',
                LastName = 'SCR564' + ROLE_TAG + role, Alias = ('s564' + r).substring(0, 5),
                Email = 'scr564fls' + r + '@scr564t.example.invalid',
                Username = 'scr564fls' + r + '@scr564t.example.invalid',
                EmailEncodingKey = 'UTF-8', LanguageLocaleKey = 'en_US',
                LocaleSidKey = 'en_US', TimeZoneSidKey = 'America/Los_Angeles'));
        }
        insert users;
        List<PermissionSet> sets = [SELECT Id, Name FROM PermissionSet
            WHERE Name IN ('SCRUM564_QM_Manage', 'SCRUM564_Sales_Entry', 'SCRUM564_Service_Entry', 'SCRUM564_Recall_Read')];
        Map<String, Id> psByName = new Map<String, Id>();
        for (PermissionSet ps : sets) { psByName.put(ps.Name, ps.Id); }
        List<PermissionSetAssignment> assignments = new List<PermissionSetAssignment>();
        for (User u : users) {
            String role = u.LastName.removeStart('SCR564' + ROLE_TAG).toLowerCase();
            assignments.add(new PermissionSetAssignment(AssigneeId = u.Id, PermissionSetId = psByName.get('SCRUM564_Recall_Read')));
            if (role == 'qm') {
                assignments.add(new PermissionSetAssignment(AssigneeId = u.Id, PermissionSetId = psByName.get('SCRUM564_QM_Manage')));
            } else if (role == 'sales') {
                assignments.add(new PermissionSetAssignment(AssigneeId = u.Id, PermissionSetId = psByName.get('SCRUM564_Sales_Entry')));
            } else if (role == 'svc') {
                assignments.add(new PermissionSetAssignment(AssigneeId = u.Id, PermissionSetId = psByName.get('SCRUM564_Service_Entry')));
            }
            // 'ro' bekommt NUR Recall_Read (kein Entry-PS)
        }
        insert assignments;
    }

    private static User userByRole(String role) {
        String uname = 'scr564fls' + role.toLowerCase() + '@scr564t.example.invalid';
        return [SELECT Id, Name FROM User WHERE Username = :uname LIMIT 1];
    }

    @isTest
    static void recallCreate_requiresQmRole() {
        User sales = userByRole('Sales');
        User svc = userByRole('Svc');
        User ro = userByRole('Ro');
        User qm = userByRole('Qm');
        System.runAs(sales) {
            System.assertEquals(false, Recall__c.SObjectType.getDescribe().isCreateable(), 'Sales darf keinen Recall anlegen');
            System.assertEquals(false, Recall__c.SObjectType.getDescribe().isUpdateable(), 'Sales darf keinen Recall ändern');
        }
        System.runAs(svc) {
            System.assertEquals(false, Recall__c.SObjectType.getDescribe().isCreateable(), 'Service darf keinen Recall anlegen');
        }
        System.runAs(ro) {
            System.assertEquals(false, Recall__c.SObjectType.getDescribe().isCreateable(), 'Read-only darf keinen Recall anlegen');
        }
        System.runAs(qm) {
            System.assertEquals(true, Recall__c.SObjectType.getDescribe().isCreateable(), 'QM darf Recall anlegen (positiver Kontrollfall)');
        }
    }

    @isTest
    static void entryCreate_requiresEntryPs() {
        User ro = userByRole('Ro');
        User sales = userByRole('Sales');
        User svc = userByRole('Svc');
        System.runAs(ro) {
            System.assertEquals(false, Recall_Contact__c.SObjectType.getDescribe().isCreateable(), 'ohne Entry-PS kein Kontakt-Create');
            System.assertEquals(false, Recall_Resolution__c.SObjectType.getDescribe().isCreateable(), 'ohne Entry-PS keine Resolution');
        }
        System.runAs(sales) {
            System.assertEquals(true, Recall_Contact__c.SObjectType.getDescribe().isCreateable(), 'Sales hat Kontakt-Create');
        }
        System.runAs(svc) {
            System.assertEquals(true, Recall_Contact__c.SObjectType.getDescribe().isCreateable(), 'Service hat Kontakt-Create');
        }
    }

    @isTest
    static void refusedAccounts_salesOwnAndDeputyOnly() {
        User sales = userByRole('Sales');
        User svc = userByRole('Svc');
        User qm = userByRole('Qm');
        Account own = new Account(Name = 'SCR564FLS own ' + CITIES[1], BillingCity = CITIES[1], OwnerId = sales.Id);
        Account other = new Account(Name = 'SCR564FLS other ' + CITIES[2], BillingCity = CITIES[2], OwnerId = qm.Id);
        insert new List<Account>{ own, other }; // Admin, Setup-artig vor runAs
        Set<Id> both = new Set<Id>{ own.Id, other.Id };
        System.runAs(sales) {
            Set<Id> refused = RecallEntryGuard.refusedAccounts(both);
            System.assert(refused.contains(other.Id), 'Sales: fremder Kunde (nicht Owner, kein Deputy) verweigert');
            System.assert(!refused.contains(own.Id), 'Sales: eigener Kunde erlaubt');
        }
        System.runAs(svc) {
            Set<Id> refused = RecallEntryGuard.refusedAccounts(both);
            System.assertEquals(0, refused.size(), 'Service: jeder Kunde erlaubt');
        }
    }

    @isTest
    static void deputy_resolvesViaAbsence() {
        User sales = userByRole('Sales');
        User qm = userByRole('Qm');
        // Sales ist Deputy von Qm; Qm hat eine aktive Abwesenheit => Sales deckt
        // Qms Kunden ab. (Negative-Test 430/470: describe/Guard unter runAs ist
        // der Massstab, nicht try/catch-Flags.)
        Account qmAccount = new Account(Name = 'SCR564FLS deputy ' + CITIES[3], BillingCity = CITIES[3], OwnerId = qm.Id);
        Account salesAccount = new Account(Name = 'SCR564FLS own ' + CITIES[1], BillingCity = CITIES[1], OwnerId = sales.Id);
        insert new List<Account>{ qmAccount, salesAccount };
        Set<Id> ids = new Set<Id>{ qmAccount.Id, salesAccount.Id };
        // Ohne Abwesenheit: Sales darf nur seinen eigenen Kunden.
        System.runAs(sales) {
            Set<Id> refused = RecallEntryGuard.refusedAccounts(ids);
            System.assert(refused.contains(qmAccount.Id), 'ohne Abwesenheit: fremder Kunde (QM) verweigert');
            System.assert(!refused.contains(salesAccount.Id), 'eigener Kunde erlaubt');
        }
        // Aktive Abwesenheit des QM-Owners => Sales (Deputy) deckt Qms Kunden ab.
        insert new Absence__c(Absent_User__c = qm.Id, Deputy__c = sales.Id, Start__c = Date.today().addDays(-1), End__c = Date.today().addDays(5));
        System.runAs(sales) {
            Set<Id> refused = RecallEntryGuard.refusedAccounts(ids);
            System.assert(!refused.contains(qmAccount.Id), 'aktive Abwesenheit des Owners => Deputy (Sales) darf');
            System.assert(!refused.contains(salesAccount.Id), 'eigener Kunde bleibt erlaubt');
        }
    }

}