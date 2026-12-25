/**
 * SCRUM-564 TAC1 (Design-Testkarte): Generation, Uniqueness, Statusmaschine,
 * Selbstfreigabe-Block, Vorschau-Zahlen, Danger-Flag, Delete-Verbote (AC1-AC6, AC11, AC13-Daten).
 *
 * Haus-Shape (AccountVisitInfoTest / SCRUM555/529):
 * - User + PermissionSetAssignment in @testSetup (eigene Transaktion,
 *   house Cause E: MIXED_DML — Setup-DML nicht im Test-Savepoint);
 * - Business-DML/SOQL INNERHALB von System.runAs(businessUser)
 *   (fls-gate Check C + Trigger schreibt im User-FLS-Kontext, Haus 505);
 * - Test.startTest/stopTest GENAU EIN PAAR pro Methode rund um den
 *   UNDER-TEST-AUSFUEHRUNG, schweres Fixture-DML danach/davor;
 * - try/catch mit failing-Branch fuer Error-Asserts (keine Dummy-Assertions).
 *
 * Fixture-Sicherheit (Haus 526): Namen UND Cities variiert; Serials mit
 * test-lokalem Praefix (test-hygiene-gate: Bind-Var, kein Fixwert im WHERE).
 *
 * @author developer-agent
 * @date 2026-12-25
 */
@isTest
public with sharing class SCRUM564RecallCoreTest {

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
                LastName = 'SCR564' + role, Alias = ('s564' + r).substring(0, 5),
                Email = 'scr564' + r + '@scr564t.example.invalid',
                Username = 'scr564' + r + '@scr564t.example.invalid',
                EmailEncodingKey = 'UTF-8', LanguageLocaleKey = 'en_US',
                LocaleSidKey = 'en_US', TimeZoneSidKey = 'America/Los_Angeles'));
        }
        insert users; // Setup-DML, eigene Transaktion (@testSetup)

        List<PermissionSet> sets = [SELECT Id, Name FROM PermissionSet
            WHERE Name IN ('SCRUM564_QM_Head', 'SCRUM564_QM_Manage', 'SCRUM564_Sales_Entry', 'SCRUM564_Service_Entry', 'SCRUM564_Recall_Read')];
        Map<String, Id> psByName = new Map<String, Id>();
        for (PermissionSet ps : sets) { psByName.put(ps.Name, ps.Id); }
        List<PermissionSetAssignment> assignments = new List<PermissionSetAssignment>();
        for (User u : users) {
            String role = u.LastName.removeStart('SCR564').toLowerCase();
            String psName = (role == 'head') ? 'SCRUM564_QM_Head'
                          : (role == 'qm') ? 'SCRUM564_QM_Manage'
                          : (role == 'sales') ? 'SCRUM564_Sales_Entry'
                          : 'SCRUM564_Service_Entry';
            assignments.add(new PermissionSetAssignment(AssigneeId = u.Id, PermissionSetId = psByName.get(psName)));
            assignments.add(new PermissionSetAssignment(AssigneeId = u.Id, PermissionSetId = psByName.get('SCRUM564_Recall_Read')));
        }
        insert assignments; // Setup-DML
    }

    private static User userByRole(String role) {
        String uname = 'scr564' + role.toLowerCase() + '@scr564t.example.invalid';
        return [SELECT Id, Name FROM User WHERE Username = :uname LIMIT 1];
    }

    private static String pad4(Integer i) {
        String num = String.valueOf(i);
        while (num.length() < 4) { num = '0' + num; }
        return num;
    }

    private static Product2 mkProduct(String prefix, Integer i) {
        return new Product2(Name = prefix + ' Product ' + i,
                            ProductCode = prefix + '-P' + i,
                            IsActive = true,
                            Family = 'SCR564');
    }

    private static Account mkAccount(String prefix, Integer i) {
        return new Account(Name = prefix + ' Kunde ' + i + ' ' + CITIES[Math.mod(i, CITIES.size())],
                           BillingCity = CITIES[Math.mod(i, CITIES.size())]);
    }

    private static Delivered_Device__c mkDevice(Product2 p, Account a, String serial, Date delivery) {
        return new Delivered_Device__c(Product__c = p.Id, Customer__c = a.Id,
                                       Serial_Number__c = serial, Delivery_Date__c = delivery);
    }

    private static Recall__c mkRecall(Product2 p, String prefix, String serialFrom, String serialTo, String severity) {
        return new Recall__c(Product__c = p.Id,
                             Problem_Description__c = prefix + ': Testfehler',
                             Severity__c = severity,
                             Serial_From__c = serialFrom,
                             Serial_To__c = serialTo);
    }

    /** Fixture: Produkt + 2 Kunden + 3 Geräte + Recall ( Prepared ), als QM. */
    private static Recall__c seedRecallWithDevices(User qm, String prefix, String severity, Integer deviceCount, Boolean submit) {
        Product2 p = mkProduct(prefix, 1);
        insert p; // Running-User-Kontext (Admin im Test): Product2 liegt nicht in den Ticket-PS
        Account a1 = mkAccount(prefix, 1);
        Account a2 = mkAccount(prefix, 2);
        Recall__c recall;
        System.runAs(qm) {
            insert new List<Account>{ a1, a2 }; // Ids vor Geräte-Build nötig
            List<Delivered_Device__c> devices = new List<Delivered_Device__c>();
            for (Integer i = 0; i < deviceCount; i++) {
                Account target = (Math.mod(i, 2) == 0) ? a1 : a2;
                devices.add(mkDevice(p, target, prefix + '-S-' + pad4(i), Date.today().addDays(-10 - i)));
            }
            insert devices;
            recall = mkRecall(p, prefix, prefix + '-S-0000', prefix + '-S-' + pad4(deviceCount - 1), severity);
            insert recall;
            if (submit) {
                recall.Status__c = 'Pending_Approval';
                update recall;
            }
        }
        return [SELECT Id, Status__c FROM Recall__c WHERE Id = :recall.Id];
    }

    // ------------------------------------------------------------------
    // AC4/AC5/AC13: approval starts; exactly one row per customer; all devices
    // ------------------------------------------------------------------
    @isTest
    static void generation_oneRowPerCustomer_allDevices() {
        User head = userByRole('Head');
        User qm = userByRole('Qm');
        Recall__c recall = seedRecallWithDevices(qm, 'SCR564CORE1', 'Standard', 3, true);

        Test.startTest();
        System.runAs(head) {
            Recall__c toApprove = [SELECT Id, Status__c FROM Recall__c WHERE Id = :recall.Id];
            toApprove.Status__c = 'Approved';
            update toApprove;
        }
        Test.stopTest();

        Recall__c after = [SELECT Id, Status__c, Started_At__c, Approved_By__c,
                                  Affected_Customer_Count__c, Affected_Device_Count__c
                           FROM Recall__c WHERE Id = :recall.Id];
        System.assertEquals('Approved', after.Status__c);
        System.assertNotEquals(null, after.Started_At__c, 'Started_At system-set at approval');
        System.assertEquals(head.Id, after.Approved_By__c, 'Approved_By system-set');

        List<Recall_Customer__c> rcus = [SELECT Id, Account__c, Status__c, Device_Total__c, Device_Open__c, Deadline_At__c
                                         FROM Recall_Customer__c WHERE Recall__c = :recall.Id];
        System.assertEquals(2, rcus.size(), 'AC5: genau eine Zeile pro Kunde');
        Map<Id, Recall_Customer__c> byAccount = new Map<Id, Recall_Customer__c>();
        for (Recall_Customer__c r : rcus) {
            byAccount.put(r.Account__c, r);
            System.assertEquals('Not_Informed', r.Status__c);
            System.assertNotEquals(null, r.Deadline_At__c, 'Deadline aus Started_At + 10 Werktage');
        }
        // seedRecallWithDevices: i%2==0 -> a1 (2 Geräte), i==1 -> a2 (1 Gerät)
        System.assertEquals(3, Integer.valueOf(byAccount.values()[0].Device_Total__c) + Integer.valueOf(byAccount.values()[1].Device_Total__c),
                            'Geräte zusammen = 3 (a1=2, a2=1)');
        List<Affected_Device__c> adps = [SELECT Id, Account__c, Status__c FROM Affected_Device__c WHERE Recall__c = :recall.Id];
        System.assertEquals(3, adps.size(), 'alle drei Geräte gesnapshottet');
        System.assertEquals(2, Integer.valueOf(after.Affected_Customer_Count__c), 'Rollup Kunden');
        System.assertEquals(3, Integer.valueOf(after.Affected_Device_Count__c), 'Rollup Geräte');
    }

    // ------------------------------------------------------------------
    // AC1: serial unique — Plattform + Guard nennt das haltende Gerät
    // ------------------------------------------------------------------
    @isTest
    static void serialUnique_guardNamesOwner() {
        User qm = userByRole('Qm');
        Product2 p = mkProduct('SCR564CORE2', 1);
        insert p;
        Account a = mkAccount('SCR564CORE2', 1);
        System.runAs(qm) {
            insert a;
            insert mkDevice(p, a, 'SCR564CORE2-X-0001', Date.today());
            // Gleiche Serial im selben Batch -> Guard (in-Batch-Seen)
            Boolean threw = false;
            try {
                insert new List<Delivered_Device__c>{
                    mkDevice(p, a, 'SCR564CORE2-X-0001', Date.today()),
                    mkDevice(p, a, 'SCR564CORE2-X-0002', Date.today())
                };
            } catch (DmlException e) {
                threw = true;
                System.assert(e.getMessage().contains('already on device'), 'Guard-Meldung nennt das haltende Gerät: ' + e.getMessage());
            }
            System.assert(threw, 'Duplikat-Serial im Batch muss abgelehnt werden');

            // Update-Pfad: zweites Gerät anlegen, dann Serial-Kollision per Update
            insert mkDevice(p, a, 'SCR564CORE2-X-0002', Date.today());
            Delivered_Device__c first = [SELECT Id, Serial_Number__c FROM Delivered_Device__c WHERE Serial_Number__c = 'SCR564CORE2-X-0001' LIMIT 1];
            first.Serial_Number__c = 'SCR564CORE2-X-0002'; // kollidiert mit X-0002
            threw = false;
            try {
                update first;
            } catch (DmlException e) {
                threw = true;
                System.assert(e.getMessage().contains('already on device'), 'Update-Guard nennt das haltende Gerät');
            }
            System.assert(threw, 'Serien-Kollision beim Update muss abgelehnt werden');
        }
    }

    // ------------------------------------------------------------------
    // AC4: Statusmaschine — illegale Übergänge, Rollen, Selbstfreigabe
    // ------------------------------------------------------------------
    @isTest
    static void statusMachine_guards() {
        User head = userByRole('Head');
        User qm = userByRole('Qm');
        User svc = userByRole('Svc');
        Recall__c recall = seedRecallWithDevices(qm, 'SCR564CORE3', 'Standard', 2, false);

        System.runAs(svc) {
            Recall__c r = [SELECT Id, Status__c FROM Recall__c WHERE Id = :recall.Id];
            r.Status__c = 'Pending_Approval';
            Boolean threw = false;
            try { update r; } catch (DmlException e) {
                threw = true;
                System.assert(e.getMessage().contains('only quality management'), e.getMessage());
            }
            System.assert(threw, 'Service darf nicht einreichen');
        }
        System.runAs(qm) {
            Recall__c r = [SELECT Id, Status__c FROM Recall__c WHERE Id = :recall.Id];
            r.Status__c = 'Approved';
            Boolean threw = false;
            try { update r; } catch (DmlException e) {
                threw = true;
                System.assert(e.getMessage().contains('not allowed'), e.getMessage());
            }
            System.assert(threw, 'Prepared -> Approved direkt ist illegal');
            // legaler Submit
            r.Status__c = 'Pending_Approval';
            update r;
            // QM darf nicht godgenehmigen
            Recall__c r2 = [SELECT Id, Status__c FROM Recall__c WHERE Id = :recall.Id];
            r2.Status__c = 'Approved';
            threw = false;
            try { update r2; } catch (DmlException e) {
                threw = true;
                System.assert(e.getMessage().contains('head of quality'), e.getMessage());
            }
            System.assert(threw, 'QM darf nicht godgenehmigen');
        }
        System.runAs(head) {
            // Reject: Pending -> Prepared nur durch Head
            Recall__c r = [SELECT Id, Status__c FROM Recall__c WHERE Id = :recall.Id];
            r.Status__c = 'Prepared';
            update r; // darf durchlaufen
        }
        Recall__c finalState = [SELECT Id, Status__c FROM Recall__c WHERE Id = :recall.Id];
        System.assertEquals('Prepared', finalState.Status__c, 'Head-Reject landet auf Prepared');
    }

    @isTest
    static void selfApproval_blocked() {
        User head = userByRole('Head');
        Product2 p = mkProduct('SCR564CORE4', 1);
        insert p;
        Account a = mkAccount('SCR564CORE4', 1);
        Recall__c recall;
        System.runAs(head) {
            insert a;
            insert mkDevice(p, a, 'SCR564CORE4-S-0001', Date.today());
            recall = mkRecall(p, 'SCR564CORE4', 'SCR564CORE4-S-0000', 'SCR564CORE4-S-0001', 'Standard');
            insert recall; // CreatedBy = Head
            recall.Status__c = 'Pending_Approval';
            update recall;
            // frisch quellen: der In-Memory-Objekt trägt CreatedBy nicht (Systemfeld),
            // der Guard liest es aber aus Trigger.new — Test muss den DB-Stand spiegeln
            Recall__c toApprove = [SELECT Id, Status__c, CreatedBy.Id FROM Recall__c WHERE Id = :recall.Id];
            System.assertEquals(head.Id, toApprove.CreatedBy.Id, 'Fixture-Voraussetzung: Head hat selbst angelegt');
            toApprove.Status__c = 'Approved';
            Boolean threw = false;
            try { update toApprove; } catch (DmlException e) {
                threw = true;
                System.assert(e.getMessage().contains('self-approval'), e.getMessage());
            }
            System.assert(threw, 'Selbstfreigabe ist blockiert (AC4)');
        }
    }

    // ------------------------------------------------------------------
    // AC8: Close nur wenn alle Kunden finished — sonst Grund + Head
    // ------------------------------------------------------------------
    @isTest
    static void close_guard_needsAllFinishedOrReason() {
        User head = userByRole('Head');
        User qm = userByRole('Qm');
        Recall__c recall = seedRecallWithDevices(qm, 'SCR564CORE5', 'Standard', 2, true);
        System.runAs(head) {
            Recall__c r = [SELECT Id, Status__c FROM Recall__c WHERE Id = :recall.Id];
            r.Status__c = 'Approved';
            update r;
        }
        // Ein Kunde offen (nicht informiert) -> Close ohne Grund
        Boolean threw = false;
        System.runAs(head) {
            Recall__c r = [SELECT Id, Status__c FROM Recall__c WHERE Id = :recall.Id];
            r.Status__c = 'Closed';
            try { update r; } catch (DmlException e) {
                threw = true;
                System.assert(e.getMessage().contains('not finished'), e.getMessage());
            }
        }
        System.assert(threw, 'Close mit offenen Kunden ohne Grund muss scheitern');
        // Early Close mit Grund durch Head
        System.runAs(head) {
            Recall__c r = [SELECT Id, Status__c FROM Recall__c WHERE Id = :recall.Id];
            r.Status__c = 'Closed';
            r.Early_Close_Reason__c = 'SCR564CORE5:ilit — Risiko bewertet';
            update r;
        }
        Recall__c closed = [SELECT Id, Status__c FROM Recall__c WHERE Id = :recall.Id];
        System.assertEquals('Closed', closed.Status__c, 'Early Close mit Grund klappt');
        // Offene Kunden bleiben sichtbar (Reihen werden nie gelöscht)
        List<Recall_Customer__c> rcus = [SELECT Id FROM Recall_Customer__c WHERE Recall__c = :recall.Id];
        System.assertEquals(2, rcus.size(), 'offene Kunden bleiben nach Early Close sichtbar');
    }

    // ------------------------------------------------------------------
    // AC3: Vorschau — typo-Schutz vor dem Start
    // ------------------------------------------------------------------
    @isTest
    static void preview_countsBeforeStart() {
        User qm = userByRole('Qm');
        Recall__c recall = seedRecallWithDevices(qm, 'SCR564CORE6', 'Standard', 3, true);
        RecallScopeService.Preview preview = RecallPreviewController.preview(recall.Id);
        System.assertEquals(3, preview.deviceCount, 'Vorschau: 3 Geräte im Scope');
        System.assertEquals(2, preview.customerCount, 'Vorschau: 2 Kunden');
    }

    // ------------------------------------------------------------------
    // AC11: Danger-Flag auf bei Gefahr-Recall, weg bei Closed
    // ------------------------------------------------------------------
    @isTest
    static void dangerFlag_onDuringGefahrRecall_offAfterClose() {
        User head = userByRole('Head');
        User qm = userByRole('Qm');
        Recall__c recall = seedRecallWithDevices(qm, 'SCR564CORE7', 'Gefahr_fuer_Personen', 2, true);
        System.runAs(head) {
            Recall__c r = [SELECT Id, Status__c FROM Recall__c WHERE Id = :recall.Id];
            r.Status__c = 'Approved';
            update r;
        }
        List<Account> accountsWithFlag = [SELECT Id, Gefaehrlicher_Recall_Aktiv__c FROM Account WHERE Gefaehrlicher_Recall_Aktiv__c = true];
        System.assertEquals(2, accountsWithFlag.size(), 'AC11: beide Kunden geflaggt');
        System.runAs(head) {
            Recall__c r = [SELECT Id, Status__c FROM Recall__c WHERE Id = :recall.Id];
            r.Status__c = 'Closed';
            r.Early_Close_Reason__c = 'SCR564CORE7: Testabschluss';
            update r;
        }
        List<Account> stillFlagged = [SELECT Id FROM Account WHERE Id IN :accountsWithFlag AND Gefaehrlicher_Recall_Aktiv__c = true];
        System.assertEquals(0, stillFlagged.size(), 'Flag weg, sobald der Recall Closed ist');
    }

    // ------------------------------------------------------------------
    // Audit: Recall/RCU/ADP werden nie gelöscht
    // ------------------------------------------------------------------
    @isTest
    static void deletes_areRefused() {
        User head = userByRole('Head');
        User qm = userByRole('Qm');
        Recall__c recall = seedRecallWithDevices(qm, 'SCR564CORE8', 'Standard', 1, true);
        System.runAs(head) {
            Recall__c r = [SELECT Id, Status__c FROM Recall__c WHERE Id = :recall.Id];
            r.Status__c = 'Approved';
            update r;
        }
        List<Recall_Customer__c> rcus = [SELECT Id FROM Recall_Customer__c WHERE Recall__c = :recall.Id];
        List<Affected_Device__c> adps = [SELECT Id FROM Affected_Device__c WHERE Recall__c = :recall.Id];
        Boolean threwRcu = false;
        Boolean threwAdp = false;
        Boolean threwRecall = false;
        try { delete rcus; } catch (DmlException e) { threwRcu = true; }
        try { delete adps; } catch (DmlException e) { threwAdp = true; }
        try { delete new List<Recall__c>{ [SELECT Id FROM Recall__c WHERE Id = :recall.Id] }; } catch (DmlException e) { threwRecall = true; }
        System.assert(threwRcu, 'RCU-Delete verweigert');
        System.assert(threwAdp, 'ADP-Delete verweigert');
        System.assert(threwRecall, 'Recall-Delete verweigert');
    }

    // ------------------------------------------------------------------
    // AC6 (Review F3): Ein unbestätigter Kontakt LAESST den RCU auf
    // Not_Informed — erst die Personenbestätigung (hier per Korrektur,
    // da Eintraege immutabel sind) macht den Kunden informiert. Ohne
    // diesen Assert waere die Handler-Bedingung nicht falsifizierbar.
    // ------------------------------------------------------------------
    @isTest
    static void unconfirmedContact_doesNotInform_confirmedCorrectionDoes() {
        User head = userByRole('Head');
        User qm = userByRole('Qm');
        User svc = userByRole('Svc');
        Product2 p = mkProduct('SCR564CORE9', 1);
        insert p; // Running-User-Kontext (Admin im Test), wie seedRecallWithDevices
        Account a = mkAccount('SCR564CORE9', 1);
        Recall__c recall;
        System.runAs(qm) {
            insert a;
            insert mkDevice(p, a, 'SCR564CORE9-S-0000', Date.today());
            recall = mkRecall(p, 'SCR564CORE9', 'SCR564CORE9-S-0000', 'SCR564CORE9-S-0000', 'Standard');
            insert recall;
            recall.Status__c = 'Pending_Approval';
            update recall;
        }
        System.runAs(head) {
            Recall__c r = [SELECT Id, Status__c FROM Recall__c WHERE Id = :recall.Id];
            r.Status__c = 'Approved';
            update r;
        }
        Recall_Customer__c rcu = [SELECT Id, Status__c FROM Recall_Customer__c
                                  WHERE Recall__c = :recall.Id AND Account__c = :a.Id LIMIT 1];
        System.assertEquals('Not_Informed', rcu.Status__c, 'Fixture-Voraussetzung');

        // Erster Kontakt: Anruf ohne Personenbestätigung (Anrufbeantwortung zaehlt nicht)
        System.runAs(svc) {
            insert new Recall_Contact__c(Recall_Customer__c = rcu.Id, Channel__c = 'Telefon',
                                         Person_Confirmed__c = false, Statement__c = 'SCR564CORE9: Anrufbeantworter');
        }
        Recall_Customer__c afterUnconfirmed = [SELECT Id, Status__c, Informed_At__c FROM Recall_Customer__c WHERE Id = :rcu.Id];
        System.assertEquals('Not_Informed', afterUnconfirmed.Status__c,
            'AC6: unbestaetigter Kontakt laesst den Kunden NICHT informiert');
        System.assertEquals(null, afterUnconfirmed.Informed_At__c, 'Informed_At bleibt leer');

        // Korrektur mit Personenbestätigung (Immutabilität: neue Zeile via Supersedes)
        Recall_Contact__c original = [SELECT Id FROM Recall_Contact__c WHERE Recall_Customer__c = :rcu.Id LIMIT 1];
        System.runAs(svc) {
            insert new Recall_Contact__c(Recall_Customer__c = rcu.Id, Channel__c = 'Telefon',
                                         Person_Confirmed__c = true, Supersedes__c = original.Id,
                                         Correction_Reason__c = 'SCR564CORE9: rueckwirkende Bestaetigung',
                                         Statement__c = 'SCR564CORE9: Kunde bestaetigt');
        }
        Recall_Customer__c afterConfirmed = [SELECT Id, Status__c, Informed_At__c, Informed_By__c FROM Recall_Customer__c WHERE Id = :rcu.Id];
        System.assertEquals('Informed', afterConfirmed.Status__c, 'AC6: bestaetigte Korrekturinformierung setzt Informed');
        System.assertNotEquals(null, afterConfirmed.Informed_At__c);
        System.assertEquals(svc.Id, afterConfirmed.Informed_By__c, 'Informed_By = der Erfasser');
    }

}
