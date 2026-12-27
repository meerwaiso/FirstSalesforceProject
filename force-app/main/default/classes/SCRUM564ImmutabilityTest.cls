/**
 * SCRUM-564 TAC3 (Design-Testkarte): AC14 — Entry-Objekte (Kontakt, Resolution)
 * und Customer-History sind unveränderlich. Korrekturen = NEUE Zeile mit
 * Supersedes + Pflicht-Grund. Eine bestätigte Korrekturinformierung setzt den
 * RCU auf Informed (AC6 über den Korrekturpfad).
 *
 * Haus-Shape wie SCRUM564RecallCoreTest (@testSetup User+PS, runAs für
 * Business-DML, try/catch mit failing-Branch für Error-Asserts).
 *
 * @author developer-agent
 * @date 2026-12-25
 */
@isTest
public with sharing class SCRUM564ImmutabilityTest {

    private static final String ROLE_TAG = 'IMM';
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
        Product2 product; Account account; Delivered_Device__c device;
        Recall__c recall; Recall_Customer__c rcu; Affected_Device__c adp;
    }

    /** Voll-Seed: Produkt, Kunde, Gerät, Recall (eingereicht+genehmigt) => Generation erzeugt RCU+ADP. */
    private static Seed seedApproved(String prefix) {
        return seedApproved(prefix, CITIES[1], 'Kunde');
    }

    /**
     * Ueberladung fuer den zweiten, fremden Seed in contactImmutable_correctionWorks
     * (SCRUM-569): andere BillingCity + anderes Namenswort, damit die aktiven
     * Standard-Duplikatregeln (Account, Test-Org = Prod-Regelstand) die beiden
     * Seeds nicht mehr als aehnlich erkennen. Die Assertions der Methode nennen
     * keine Account-Namen — nur die fremde Kundenzeile ist betroffen.
     */
    private static Seed seedApproved(String prefix, String city, String nameWord) {
        Seed s = new Seed();
        s.product = new Product2(Name = prefix + ' Product', ProductCode = prefix + '-P1', IsActive = true, Family = 'SCR564');
        insert s.product;
        s.account = new Account(Name = prefix + ' ' + nameWord + ' ' + city, BillingCity = city);
        System.runAs(userByRole('Qm')) {
            insert s.account;
            s.device = new Delivered_Device__c(Product__c = s.product.Id, Customer__c = s.account.Id, Serial_Number__c = prefix + '-S-0000', Delivery_Date__c = Date.today().addDays(-10));
            insert s.device;
            s.recall = new Recall__c(Product__c = s.product.Id, Problem_Description__c = prefix + ': Test', Severity__c = 'Standard', Serial_From__c = prefix + '-S-0000', Serial_To__c = prefix + '-S-0000');
            insert s.recall;
            s.recall.Status__c = 'Pending_Approval';
            update s.recall;
        }
        System.runAs(userByRole('Head')) {
            Recall__c r = [SELECT Id, Status__c FROM Recall__c WHERE Id = :s.recall.Id];
            r.Status__c = 'Approved';
            update r;
        }
        s.rcu = [SELECT Id, Status__c FROM Recall_Customer__c WHERE Recall__c = :s.recall.Id AND Account__c = :s.account.Id LIMIT 1];
        s.adp = [SELECT Id, Status__c FROM Affected_Device__c WHERE Recall__c = :s.recall.Id AND Device__c = :s.device.Id LIMIT 1];
        return s;
    }

    @isTest
    static void contactImmutable_correctionWorks() {
        Seed s = seedApproved('SCR564IMM1');
        User svc = userByRole('Svc');
        Recall_Contact__c contact;
        System.runAs(svc) {
            contact = new Recall_Contact__c(Recall_Customer__c = s.rcu.Id, Channel__c = 'Telefon', Person_Confirmed__c = false, Statement__c = 'SCR564IMM1: erster Versuch');
            insert contact;
            // Update verweigert — auch durch den Creator
            contact.Statement__c = 'SCR564IMM1: manipuliert';
            Boolean threw = false;
            try { update contact; } catch (DmlException e) {
                threw = true;
                System.assert(e.getMessage().contains('immutable'), e.getMessage());
            }
            System.assert(threw, 'AC14: Kontakt-Update ist unveränderlich');
            // Delete verweigert
            threw = false;
            try { delete contact; } catch (DmlException e) {
                threw = true;
                System.assert(e.getMessage().contains('never deleted'), e.getMessage());
            }
            System.assert(threw, 'AC14: Kontakt-Delete ist verweigert');
            // Korrektur ohne Grund verweigert
            threw = false;
            try {
                insert new Recall_Contact__c(Recall_Customer__c = s.rcu.Id, Channel__c = 'Email', Supersedes__c = contact.Id);
            } catch (DmlException e) {
                threw = true;
                System.assert(e.getMessage().contains('correction reason'), e.getMessage());
            }
            System.assert(threw, 'Korrektur braucht einen Grund');
            // Korrektur auf fremde RCU-Zeile verweigert
            // (SCRUM-569: andere Stadt + anderes Namenswort — aktive Duplikatregeln
            // duerfen die beiden Account-Seeds nicht mehr als Treffer paaren)
            Seed other = seedApproved('SCR564IMM1X', CITIES[0], 'Partner');
            threw = false;
            try {
                insert new Recall_Contact__c(Recall_Customer__c = other.rcu.Id, Channel__c = 'Email', Supersedes__c = contact.Id, Correction_Reason__c = 'SCR564IMM1: falscher Zweck');
            } catch (DmlException e) {
                threw = true;
                System.assert(e.getMessage().contains('same customer row'), e.getMessage());
            }
            System.assert(threw, 'Korrektur muss zur selben Kundenzeile gehören');
            // Gültige Korrektur mit Grund + Personenbestätigung => RCU Informed
            insert new Recall_Contact__c(Recall_Customer__c = s.rcu.Id, Channel__c = 'Email', Supersedes__c = contact.Id, Correction_Reason__c = 'SCR564IMM1: Tippfehler', Person_Confirmed__c = true, Statement__c = 'SCR564IMM1: bestätigt');
        }
        Recall_Customer__c after = [SELECT Id, Status__c, Informed_At__c FROM Recall_Customer__c WHERE Id = :s.rcu.Id];
        System.assertEquals('Informed', after.Status__c, 'bestätigte Korrekturinformierung setzt RCU auf Informed (AC6)');
        System.assertNotEquals(null, after.Informed_At__c);
    }

    @isTest
    static void resolutionImmutable_correctionWorks() {
        Seed s = seedApproved('SCR564IMM2');
        User svc = userByRole('Svc');
        Recall_Resolution__c resolution;
        System.runAs(svc) {
            resolution = new Recall_Resolution__c(Affected_Device__c = s.adp.Id, Resolution_Type__c = 'Ersetzt', Resolution_Date__c = Date.today());
            insert resolution;
            Boolean threw = false;
            try {
                resolution.Resolution_Type__c = 'Repariert';
                update resolution;
            } catch (DmlException e) {
                threw = true;
                System.assert(e.getMessage().contains('immutable'), e.getMessage());
            }
            System.assert(threw, 'AC14: Resolution-Update verweigert');
            threw = false;
            try { delete resolution; } catch (DmlException e) {
                threw = true;
                System.assert(e.getMessage().contains('never deleted'), e.getMessage());
            }
            System.assert(threw, 'AC14: Resolution-Delete verweigert');
            // Korrektur ohne Grund verweigert
            threw = false;
            try {
                insert new Recall_Resolution__c(Affected_Device__c = s.adp.Id, Resolution_Type__c = 'Repariert', Resolution_Date__c = Date.today(), Supersedes__c = resolution.Id);
            } catch (DmlException e) {
                threw = true;
                System.assert(e.getMessage().contains('correction reason'), e.getMessage());
            }
            System.assert(threw, 'Resolutions-Korrektur braucht einen Grund');
            // Gültige Korrektur
            insert new Recall_Resolution__c(Affected_Device__c = s.adp.Id, Resolution_Type__c = 'Repariert', Resolution_Date__c = Date.today(), Supersedes__c = resolution.Id, Correction_Reason__c = 'SCR564IMM2: Typ falsch');
        }
        // Original + Korrektur existieren beide (Audit-Trail)
        List<Recall_Resolution__c> rows = [SELECT Id FROM Recall_Resolution__c WHERE Affected_Device__c = :s.adp.Id];
        System.assertEquals(2, rows.size(), 'Korrektur ergänzt, löscht nicht');
    }

    @isTest
    static void historyImmutable() {
        Seed s = seedApproved('SCR564IMM3');
        Device_Customer_History__c h = new Device_Customer_History__c(Device__c = s.device.Id, Former_Customer__c = s.account.Id, New_Customer__c = s.account.Id, Change_Date__c = Date.today());
        insert h; // Running-User (Admin)
        Boolean threw = false;
        try {
            h.Change_Date__c = Date.today().addDays(1);
            update h;
        } catch (DmlException e) {
            threw = true;
            System.assert(e.getMessage().contains('immutable'), e.getMessage());
        }
        System.assert(threw, 'AC2/AC14: History-Update verweigert');
        threw = false;
        try { delete h; } catch (DmlException e) {
            threw = true;
            System.assert(e.getMessage().contains('never deleted'), e.getMessage());
        }
        System.assert(threw, 'AC2/AC14: History-Delete verweigert');
    }
}
