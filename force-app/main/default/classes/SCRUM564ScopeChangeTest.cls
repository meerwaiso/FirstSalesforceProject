/**
 * SCRUM-564 TAC2 (Design-Testkarte): AC10 — Scope-Änderung und Mid-Recall-Move.
 *
 * - Delta bei erweiterter Serial-Range unter Approved: bestehende Einträge
 *   behalten alles Recorded (auch einen bereitsinformierten Kunden), nur
 *   neue Geräte/Eigen­tümer kommen dazu.
 * - Finished-Kunde bekommt neues affected Device => reopen (Status
 *   Not_Informed, Flags leer, neue Deadline ab Scope-Änderung).
 * - Gerät zieht zu einem anderen Kunden während des Recalls: neuer ADP-
 *   Episode + RCU-Zeile für den neuen Kunden (der muss informiert werden),
 *   alte Zeile bleibt (O-2), History-Zeile geschrieben.
 *
 * Haus-Shape wie SCRUM564RecallCoreTest (@testSetup User+PS, runAs für
 * Business-DML, ein startTest/stopTest-Paar pro Methode).
 *
 * @author developer-agent
 * @date 2026-12-25
 */
@isTest
public with sharing class SCRUM564ScopeChangeTest {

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
                LastName = 'SCR564SC' + role, Alias = ('s564sc' + r).substring(0, 6),
                Email = 'scr564sc' + r + '@scr564t.example.invalid',
                Username = 'scr564sc' + r + '@scr564t.example.invalid',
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
            String role = u.LastName.removeStart('SCR564SC').toLowerCase();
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
        String uname = 'scr564sc' + role.toLowerCase() + '@scr564t.example.invalid';
        return [SELECT Id, Name FROM User WHERE Username = :uname LIMIT 1];
    }

    private static String pad4(Integer i) {
        String num = String.valueOf(i);
        while (num.length() < 4) { num = '0' + num; }
        return num;
    }

    /**
     * Seed: Produkt, 2 Kunden, 3 Geräte (D1: a1/S-0000, D2: a2/S-0001, D3: a1/S-0002),
     * Recall über Range S-0000..S-0001 (2 Geräte), eingereicht + genehmigt.
     */
    private class Seed {
        Product2 product; Account a1; Account a2;
        List<Delivered_Device__c> devices; Recall__c recall;
    }

    private static Seed seedApproved(String prefix) {
        Seed s = new Seed();
        s.product = new Product2(Name = prefix + ' Product', ProductCode = prefix + '-P1', IsActive = true, Family = 'SCR564');
        insert s.product; // Running-User (Product2 liegt nicht in den Ticket-PS)
        s.a1 = new Account(Name = prefix + ' Kunde 1 ' + CITIES[1], BillingCity = CITIES[1]);
        s.a2 = new Account(Name = prefix + ' Kunde 2 ' + CITIES[2], BillingCity = CITIES[2]);
        System.runAs(userByRole('Qm')) {
            insert new List<Account>{ s.a1, s.a2 };
            // Geräte erst NACH dem Account-Insert bauen (Customer__c braucht die Id)
            s.devices = new List<Delivered_Device__c>{
                new Delivered_Device__c(Product__c = s.product.Id, Customer__c = s.a1.Id, Serial_Number__c = prefix + '-S-0000', Delivery_Date__c = Date.today().addDays(-10)),
                new Delivered_Device__c(Product__c = s.product.Id, Customer__c = s.a2.Id, Serial_Number__c = prefix + '-S-0001', Delivery_Date__c = Date.today().addDays(-9)),
                new Delivered_Device__c(Product__c = s.product.Id, Customer__c = s.a1.Id, Serial_Number__c = prefix + '-S-0002', Delivery_Date__c = Date.today().addDays(-8))
            };
            insert s.devices;
            s.recall = new Recall__c(Product__c = s.product.Id,
                Problem_Description__c = prefix + ': Testfehler',
                Severity__c = 'Standard',
                Serial_From__c = prefix + '-S-0000',
                Serial_To__c = prefix + '-S-0001');
            insert s.recall;
            s.recall.Status__c = 'Pending_Approval';
            update s.recall;
        }
        System.runAs(userByRole('Head')) {
            Recall__c r = [SELECT Id, Status__c FROM Recall__c WHERE Id = :s.recall.Id];
            r.Status__c = 'Approved';
            update r;
        }
        s.recall = [SELECT Id, Status__c FROM Recall__c WHERE Id = :s.recall.Id];
        return s;
    }

    private static Recall_Customer__c rcuFor(Recall__c recall, Account a) {
        List<Recall_Customer__c> rows = [SELECT Id, Status__c, Device_Total__c, Device_Open__c,
                                                Deadline_At__c, Informed_At__c, Informed_By__c,
                                                Reminder_Sent_At__c, Escalation_Sent_At__c, Finished_At__c
                                         FROM Recall_Customer__c
                                         WHERE Recall__c = :recall.Id AND Account__c = :a.Id];
        System.assertEquals(1, rows.size(), 'genau eine Zeile pro Kunde');
        return rows[0];
    }

    // ------------------------------------------------------------------
    // AC10: Delta behält Recorded, fügt nur Neues hinzu
    // ------------------------------------------------------------------
    @isTest
    static void scopeDelta_keepsRecordedAndAddsNew() {
        Seed s = seedApproved('SCR564SC1');
        // a2 wird informiert (Service-User, echte Personenbestätigung)
        Recall_Customer__c rcuA2 = rcuFor(s.recall, s.a2);
        System.runAs(userByRole('Svc')) {
            insert new Recall_Contact__c(Recall_Customer__c = rcuA2.Id, Channel__c = 'Telefon', Person_Confirmed__c = true, Statement__c = 'SCR564SC1: bestätigt');
        }
        Recall_Customer__c informed = rcuFor(s.recall, s.a2);
        System.assertEquals('Informed', informed.Status__c);
        System.assertNotEquals(null, informed.Informed_At__c);

        // QM extended die Range unter Approved: S-0002 kommt dazu (Gerät bei a1)
        Test.startTest();
        System.runAs(userByRole('Qm')) {
            Recall__c r = [SELECT Id, Serial_To__c FROM Recall__c WHERE Id = :s.recall.Id];
            r.Serial_To__c = 'SCR564SC1-S-0002';
            update r;
        }
        Test.stopTest();

        Recall_Customer__c a1 = rcuFor(s.recall, s.a1);
        System.assertEquals(2, Integer.valueOf(a1.Device_Total__c), 'a1 hat jetzt 2 Geräte');
        System.assertEquals(2, Integer.valueOf(a1.Device_Open__c));
        Recall_Customer__c a2After = rcuFor(s.recall, s.a2);
        System.assertEquals('Informed', a2After.Status__c, 'a2 behält seinen Recorded-Stand');
        System.assertNotEquals(null, a2After.Informed_At__c, 'Informed_At bleibt erhalten');
        System.assertEquals(1, Integer.valueOf(a2After.Device_Total__c), 'a2-Zähler unverändert');
        List<Affected_Device__c> adps = [SELECT Id FROM Affected_Device__c WHERE Recall__c = :s.recall.Id];
        System.assertEquals(3, adps.size(), 'alle 3 Geräte im Snapshot');
    }

    // ------------------------------------------------------------------
    // AC10: Finished + neues Device => reopen mit frischem Fristlauf
    // ------------------------------------------------------------------
    @isTest
    static void finishedCustomerReopensWithNewDevice() {
        Seed s = seedApproved('SCR564SC2');
        Recall_Customer__c rcuA1 = rcuFor(s.recall, s.a1);
        // Initiale Range S-0000..S-0001 deckt für a1 nur S-0000 ab (S-0002 liegt außerhalb)
        List<Affected_Device__c> a1Adps = [SELECT Id FROM Affected_Device__c WHERE Recall__c = :s.recall.Id AND Account__c = :s.a1.Id];
        System.assertEquals(1, a1Adps.size());
        // Resolve a1's only in-scope device (fixture DML, outside startTest) => a1 Finished.
        System.runAs(userByRole('Svc')) {
            List<Recall_Resolution__c> resolutions = new List<Recall_Resolution__c>();
            for (Affected_Device__c a : a1Adps) {
                resolutions.add(new Recall_Resolution__c(Affected_Device__c = a.Id, Resolution_Type__c = 'Ersetzt', Resolution_Date__c = Date.today()));
            }
            insert resolutions;
        }
        Recall_Customer__c finished = rcuFor(s.recall, s.a1);
        System.assertEquals('Finished', finished.Status__c, 'alle Geräte erledigt => Kunde finished');

        // EIN startTest/stopTest-Paar pro Methode (Haus-Regel). Scope-Änderung bringt
        // ein neues Gerät für a1; S-0002 (a1, bisher außerhalb) kommt mit dazu.
        Test.startTest();
        System.runAs(userByRole('Qm')) {
            insert new Delivered_Device__c(Product__c = s.product.Id, Customer__c = s.a1.Id, Serial_Number__c = 'SCR564SC2-S-0003', Delivery_Date__c = Date.today());
            Recall__c r = [SELECT Id, Serial_To__c FROM Recall__c WHERE Id = :s.recall.Id];
            r.Serial_To__c = 'SCR564SC2-S-0003';
            update r;
        }
        Test.stopTest();
        Recall_Customer__c reopened = rcuFor(s.recall, s.a1);
        System.assertEquals('Not_Informed', reopened.Status__c, 'reopen: Kunde ist wieder zu informieren');
        System.assertEquals(null, reopened.Informed_At__c, 'Flags zurückgesetzt');
        System.assertEquals(null, reopened.Reminder_Sent_At__c);
        System.assertEquals(null, reopened.Escalation_Sent_At__c);
        System.assertEquals(null, reopened.Finished_At__c);
        System.assertEquals(3, Integer.valueOf(reopened.Device_Total__c), 'S-0000 erledigt + S-0002/S-0003 neu im Scope');
        System.assertEquals(2, Integer.valueOf(reopened.Device_Open__c), 'S-0002 und S-0003 offen');
        System.assertNotEquals(null, reopened.Deadline_At__c, 'neue Deadline ab Scope-Änderung');
    }

    // ------------------------------------------------------------------
    // AC10: Mid-Recall-Move — neuer Kunde informiert, alte Zeile bleibt
    // ------------------------------------------------------------------
    @isTest
    static void midRecallMove_newCustomerInformedOldRowStays() {
        Seed s = seedApproved('SCR564SC3');
        Account a3 = new Account(Name = 'SCR564SC3 Kunde 3 ' + CITIES[3], BillingCity = CITIES[3]);
        Delivered_Device__c moving = [SELECT Id, Customer__c FROM Delivered_Device__c WHERE Serial_Number__c = 'SCR564SC3-S-0000'];
        Recall_Customer__c oldRcu = rcuFor(s.recall, s.a1);

        Test.startTest();
        System.runAs(userByRole('Sales')) {
            insert a3;
            moving.Customer__c = a3.Id;
            update moving;
        }
        Test.stopTest();

        // History-Zeile written
        List<Device_Customer_History__c> history = [SELECT Id, Former_Customer__c, New_Customer__c, Change_Date__c
                                                    FROM Device_Customer_History__c WHERE Device__c = :moving.Id];
        System.assertEquals(1, history.size(), 'AC2: eine History-Zeile pro Wechsel');
        System.assertEquals(s.a1.Id, history[0].Former_Customer__c);
        System.assertEquals(a3.Id, history[0].New_Customer__c);
        System.assertEquals(Date.today(), history[0].Change_Date__c);

        // neuer ADP-Episode für a3, alte Zeile (a1) bleibt Open
        List<Affected_Device__c> adpsForMoving = [SELECT Id, Account__c, Status__c FROM Affected_Device__c WHERE Device__c = :moving.Id];
        System.assertEquals(2, adpsForMoving.size(), 'neue Episode + alte Zeile bleibt (O-2)');
        boolean oldStays = false;
        boolean newEpisode = false;
        for (Affected_Device__c a : adpsForMoving) {
            if (a.Account__c == s.a1.Id && a.Status__c == 'Open') { oldStays = true; }
            if (a.Account__c == a3.Id && a.Status__c == 'Open') { newEpisode = true; }
        }
        System.assert(oldStays, 'alte Zeile bleibt Open (O-2 Default)');
        System.assert(newEpisode, 'neuer Kunde hat eine offene Episode');

        // RCU für den neuen Kunden: exists, Not_Informed, Deadline ab jetzt
        Recall_Customer__c newRcu = rcuFor(s.recall, a3);
        System.assertEquals('Not_Informed', newRcu.Status__c, 'neuer Kunde muss informiert werden');
        System.assertNotEquals(null, newRcu.Deadline_At__c);
        // alter RCU bleibt sichtbar
        Recall_Customer__c stillOld = rcuFor(s.recall, s.a1);
        System.assertNotEquals(null, stillOld.Id);
    }
}
