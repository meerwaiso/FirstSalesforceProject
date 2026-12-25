/**
 * SCRUM-564 Review F2: Controller-Tests für RecallOverviewController (AC13)
 * und RecallCaseController (AC12) — vorher hatten beide Controller null
 * Test-Referenzen über alle fünf Klassen.
 *
 * Beide Controller sind `with sharing`; die Aufrufe laufen deshalb unter
 * runAs(businessUser), damit Sharing/FLS/SECURITY_ENFORCED wirklich geprüft
 * werden. Haus-Shape wie SCRUM564RecallCoreTest (@testSetup User+PS,
 * Business-DML in runAs, try/catch mit failing-Branch, EIN
 * startTest/stopTest-Paar pro Methode).
 *
 * ROLE_TAG 'CTRL' — eindeutige Usernamen, keine Kollision mit den anderen
 * SCRUM-564-Testklassen (CORE/SCOPE/IMM/DLB/FLS).
 *
 * @author developer-agent
 * @date 2026-12-25
 */
@isTest
public with sharing class SCRUM564ControllerTest {

    private static final String ROLE_TAG = 'CTRL';
    private static final String[] CITIES = new String[] {
        'Berlin', 'Hamburg', 'Muenchen', 'Köln', 'Leipzig', 'Dresden'
    };

    @testSetup
    static void setup() {
        Profile p = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1];
        List<User> users = new List<User>();
        for (String role : new List<String>{ 'Head', 'Qm', 'Sales', 'Svc' }) {
            String r = role.toLowerCase();
            users.add(new User(ProfileId = p.Id, FirstName = 'Recall',
                LastName = 'SCR564' + ROLE_TAG + role, Alias = ('s564' + r).substring(0, 5),
                Email = 'scr564' + ROLE_TAG.toLowerCase() + r + '@scr564t.example.invalid',
                Username = 'scr564' + ROLE_TAG.toLowerCase() + r + '@scr564t.example.invalid',
                EmailEncodingKey = 'UTF-8', LanguageLocaleKey = 'en_US',
                LocaleSidKey = 'en_US', TimeZoneSidKey = 'America/Los_Angeles'));
        }
        insert users;
        List<PermissionSet> sets = [SELECT Id, Name FROM PermissionSet
            WHERE Name IN ('SCRUM564_QM_Head', 'SCRUM564_QM_Manage', 'SCRUM564_Sales_Entry', 'SCRUM564_Service_Entry', 'SCRUM564_Recall_Read')];
        Map<String, Id> psByName = new Map<String, Id>();
        for (PermissionSet ps : sets) { psByName.put(ps.Name, ps.Id); }
        List<PermissionSetAssignment> assignments = new List<PermissionSetAssignment>();
        for (User u : users) {
            String role = u.LastName.removeStart('SCR564' + ROLE_TAG).toLowerCase();
            String psName = (role == 'head') ? 'SCRUM564_QM_Head'
                          : (role == 'qm') ? 'SCRUM564_QM_Manage'
                          : (role == 'sales') ? 'SCRUM564_Sales_Entry'
                          : 'SCRUM564_Service_Entry';
            assignments.add(new PermissionSetAssignment(AssigneeId = u.Id, PermissionSetId = psByName.get(psName)));
            assignments.add(new PermissionSetAssignment(AssigneeId = u.Id, PermissionSetId = psByName.get('SCRUM564_Recall_Read')));
        }
        insert assignments;
    }

    private static User userByRole(String role) {
        String uname = 'scr564' + ROLE_TAG.toLowerCase() + role.toLowerCase() + '@scr564t.example.invalid';
        return [SELECT Id, Name FROM User WHERE Username = :uname LIMIT 1];
    }

    private static String pad4(Integer i) {
        String num = String.valueOf(i);
        while (num.length() < 4) { num = '0' + num; }
        return num;
    }

    private class Seed {
        Recall__c recall; Account a1; Account a2;
        Recall_Customer__c rcu1; Recall_Customer__c rcu2;
    }

    /**
     * Produkt + 2 Kunden (a1 Owner=Sales, a2 Owner=QM) + 3 Geräte (a1: 2, a2: 1)
     * + Recall (eingereicht von QM, genehmigt von Head => Generation). Optional:
     * a1-RCU auf überfällig setzen (Deadline in der Vergangenheit).
     */
    private static Seed seedOpenRecall(String prefix, Boolean overdue) {
        Seed s = new Seed();
        User sales = userByRole('Sales');
        User qm = userByRole('Qm');
        Product2 p = new Product2(Name = prefix + ' Product', ProductCode = prefix + '-P1', IsActive = true, Family = 'SCR564');
        insert p; // Admin-Kontext, wie in den anderen Klassen
        s.a1 = new Account(Name = prefix + ' Kunde 1 ' + CITIES[1], BillingCity = CITIES[1], OwnerId = sales.Id);
        s.a2 = new Account(Name = prefix + ' Kunde 2 ' + CITIES[2], BillingCity = CITIES[2], OwnerId = qm.Id);
        insert new List<Account>{ s.a1, s.a2 };
        System.runAs(qm) {
            insert new List<Delivered_Device__c>{
                new Delivered_Device__c(Product__c = p.Id, Customer__c = s.a1.Id, Serial_Number__c = prefix + '-S-0000', Delivery_Date__c = Date.today().addDays(-10)),
                new Delivered_Device__c(Product__c = p.Id, Customer__c = s.a1.Id, Serial_Number__c = prefix + '-S-0001', Delivery_Date__c = Date.today().addDays(-9)),
                new Delivered_Device__c(Product__c = p.Id, Customer__c = s.a2.Id, Serial_Number__c = prefix + '-S-0002', Delivery_Date__c = Date.today().addDays(-8))
            };
            s.recall = new Recall__c(Product__c = p.Id, Problem_Description__c = prefix + ': Test', Severity__c = 'Standard', Serial_From__c = prefix + '-S-0000', Serial_To__c = prefix + '-S-0002');
            insert s.recall;
            s.recall.Status__c = 'Pending_Approval';
            update s.recall;
        }
        System.runAs(userByRole('Head')) {
            Recall__c r = [SELECT Id, Status__c FROM Recall__c WHERE Id = :s.recall.Id];
            r.Status__c = 'Approved';
            update r;
        }
        // AutoNumber reflects nicht im In-memory-Objekt (Haus 561) -> fresh query für Name
        s.recall = [SELECT Id, Name, Status__c FROM Recall__c WHERE Id = :s.recall.Id];
        s.rcu1 = [SELECT Id, Status__c FROM Recall_Customer__c WHERE Recall__c = :s.recall.Id AND Account__c = :s.a1.Id LIMIT 1];
        s.rcu2 = [SELECT Id, Status__c FROM Recall_Customer__c WHERE Recall__c = :s.recall.Id AND Account__c = :s.a2.Id LIMIT 1];
        if (overdue) {
            // RCU ist system-managed: Fixture-Pflege über den System-Guard (Haus-Pattern)
            RecallSystemGuard.begin();
            try {
                s.rcu1.Deadline_At__c = DateTime.now().addDays(-1);
                update s.rcu1;
            } finally {
                RecallSystemGuard.clear();
            }
            s.rcu1 = [SELECT Id, Status__c, Deadline_At__c FROM Recall_Customer__c WHERE Id = :s.rcu1.Id];
        }
        return s;
    }

    // ------------------------------------------------------------------
    // AC13: Management-/Behörden-Übersicht — Zähler + Überfällig-Liste
    // ------------------------------------------------------------------
    @isTest
    static void overview_countsAndOverdueList() {
        Seed s = seedOpenRecall('SCR564CTRL1', true);
        Test.startTest();
        RecallOverviewController.Overview o;
        System.runAs(userByRole('Svc')) {
            o = RecallOverviewController.overview(s.recall.Id);
        }
        Test.stopTest();
        System.assertEquals(s.recall.Name, o.recallName);
        System.assertEquals('Approved', o.status);
        System.assertEquals('Standard', o.severity);
        System.assertEquals(2, o.affectedCustomers, 'AC13: betroffene Kunden');
        System.assertEquals(3, o.affectedDevices, 'AC13: betroffene Geräte');
        System.assertEquals(0, o.informedCustomers);
        System.assertEquals(0, o.finishedCustomers);
        System.assertEquals(1, o.overdue.size(), 'AC13: genau der überfällige Kunde in der Liste');
        System.assertEquals(s.a1.Name, o.overdue[0].accountName);
        System.assertEquals(s.rcu1.Id, o.overdue[0].recallCustomerId);
    }

    // ------------------------------------------------------------------
    // AC12: Case-Panel — offene Recalls des Case-Kunden + leere Kunde-Zeile
    // ------------------------------------------------------------------
    @isTest
    static void casePanel_listsOpenRecallsAndFiltersByAccount() {
        Seed s = seedOpenRecall('SCR564CTRL2', false);
        User svc = userByRole('Svc');
        // Kunde ohne Recall => leere Liste (Filter wirkt)
        Account unrelated = new Account(Name = 'SCR564CTRL2 ohne Recall ' + CITIES[3], BillingCity = CITIES[3]);
        insert unrelated;
        List<Case> cases = new List<Case>();
        System.runAs(svc) {
            cases.add(new Case(AccountId = s.a1.Id, Origin = 'Web', Subject = 'SCR564CTRL2: Gerät', Status = 'New', Priority = 'Medium'));
            cases.add(new Case(AccountId = unrelated.Id, Origin = 'Web', Subject = 'SCR564CTRL2: ohne Recall', Status = 'New', Priority = 'Medium'));
            insert cases;
        }
        Test.startTest();
        List<RecallCaseController.OpenRecallRow> rows;
        List<RecallCaseController.OpenRecallRow> rowsUnrelated;
        System.runAs(svc) {
            rows = RecallCaseController.openRecallsForCase(cases[0].Id);
            rowsUnrelated = RecallCaseController.openRecallsForCase(cases[1].Id);
        }
        Test.stopTest();
        System.assertEquals(1, rows.size(), 'AC12: genau der offene Recall des Kunden');
        System.assertEquals(s.recall.Name, rows[0].recallName);
        System.assertEquals('Standard', rows[0].severity);
        System.assertEquals('Not_Informed', rows[0].customerStatus);
        System.assertEquals(s.rcu1.Id, rows[0].recallCustomerId);
        System.assertEquals(0, rowsUnrelated.size(), 'Kunde ohne Recall => leere Liste');
    }

    // ------------------------------------------------------------------
    // AC12+AC15: createContact — Service darf jeden Kunden, bestätigt => Informed
    // ------------------------------------------------------------------
    @isTest
    static void createContact_servicePath_informsRcu() {
        Seed s = seedOpenRecall('SCR564CTRL3', false);
        Test.startTest();
        String result;
        System.runAs(userByRole('Svc')) {
            result = RecallCaseController.createContact(s.rcu2.Id, 'Telefon', true, 'SCR564CTRL3: bestätigt');
        }
        Test.stopTest();
        System.assert(result.contains('Kontakt erfasst'), 'Rückmeldung enthält Recall-Name: ' + result);
        Recall_Customer__c after = [SELECT Id, Status__c, Informed_By__c FROM Recall_Customer__c WHERE Id = :s.rcu2.Id];
        System.assertEquals('Informed', after.Status__c, 'AC6/AC12: bestätigter Kontakt aus dem Case macht den Kunden informiert');
        System.assertEquals(userByRole('Svc').Id, after.Informed_By__c);
    }

    // ------------------------------------------------------------------
    // AC15: createContact — Sales nur eigener/Zuständigkeits-Kunde; sonst Exception
    // ------------------------------------------------------------------
    @isTest
    static void createContact_salesBlockedForForeignCustomer() {
        Seed s = seedOpenRecall('SCR564CTRL4', false);
        User sales = userByRole('Sales');
        // a1 gehört Sales (eigener Kunde => erlaubt), a2 gehört QM (fremd => verweigert)
        System.runAs(sales) {
            Boolean threw = false;
            try {
                RecallCaseController.createContact(s.rcu2.Id, 'Telefon', false, 'SCR564CTRL4: fremder Kunde');
            } catch (RecallCaseController.RecallCaseException e) {
                threw = true;
                System.assert(e.getMessage().contains('eigene Kunden'), e.getMessage());
            }
            System.assert(threw, 'AC15: Sales darf keinen fremden Kunden kontaktieren');
            String own = RecallCaseController.createContact(s.rcu1.Id, 'Telefon', false, 'SCR564CTRL4: eigener Kunde');
            System.assert(own.contains('Kontakt erfasst'), 'eigener Kunde geht');
            threw = false;
            try {
                RecallCaseController.createContact(null, 'Telefon', false, null);
            } catch (RecallCaseController.RecallCaseException e) {
                threw = true;
            }
            System.assert(threw, 'null-RCU wird abgelehnt');
        }
        List<Recall_Contact__c> foreignContacts = [SELECT Id FROM Recall_Contact__c WHERE Recall_Customer__c = :s.rcu2.Id];
        System.assertEquals(0, foreignContacts.size(), 'verweigerter Kontakt wird nicht angelegt');
        List<Recall_Contact__c> ownContacts = [SELECT Id FROM Recall_Contact__c WHERE Recall_Customer__c = :s.rcu1.Id];
        System.assertEquals(1, ownContacts.size(), 'eigener Kontakt wurde angelegt');
    }
}