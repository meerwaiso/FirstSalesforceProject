/**
 * [SCRUM-509] DiscountFlsTest — Permission-Set- und Sharing-Enforcement des neuen Prozesses.
 *
 * House-Pattern SCRUM445DiscountFlsTest / SCRUM421 / SCRUM430 / SCRUM470:
 *   Standard-User-Profil, Negative-Proben falsifizierbar (try/catch + Describe-Asserts),
 *   ein runAs-User pro Methode, PSA-Inserts im System-Kontext vor der Business-DML.
 *
 * Abgedeckt: Rep ohne Approver-PS kann nicht entscheiden (Guard + FLS), Finance kann die
 * append-only Historie nicht editieren (Guard-Trigger), fremde Reps sehen fremde Anträge nicht
 * (OWD Private + Shares), Owner und geteilter Approver sehen ihren Antrag, Rep pflegt den Grund.
 * Keine Contact-Inserts (Org-Drift ContactLeftGuardTrigger, Befund 2026-12-06).
 */
@isTest
private class SCRUM509DiscountFlsTest {

    private static User mkUser(String tag) {
        Profile p = [SELECT Id, Name FROM Profile WHERE Name = 'Standard User' LIMIT 1];
        User u = new User(
            ProfileId         = p.Id,
            LastName          = 'SCRUM509FLS ' + tag,
            Alias             = tag,
            Email             = tag + '@scr509fls.example.invalid',
            Username          = 'scr509fls_' + tag + '_' + String.valueOf(System.now().getTime()) + '@scr509fls.example.invalid',
            EmailEncodingKey  = 'UTF-8',
            LanguageLocaleKey = 'en_US',
            LocaleSidKey      = 'en_US',
            TimeZoneSidKey    = 'America/Los_Angeles'
        );
        insert u;
        return u;
    }

    private static User mkUserWithPS(String tag, String[] psNames) {
        // NICHT in CMOM-Methoden aufrufen (house Cause E: PSA-Insert + CMOM-Insert
        // ist in derselben Transaktion verboten). Nur-Verwendung: finance_cannotEditHistory.
        User u = mkUser(tag);
        grantPS(u, psNames);
        return u;
    }

    private static Map<String, Id> PSIDS;
    private static Map<String, Id> psIds(String[] names) {
        if (PSIDS == null) { PSIDS = new Map<String, Id>(); }
        List<String> missing = new List<String>();
        for (String n : names) { if (!PSIDS.containsKey(n)) { missing.add(n); } }
        if (!missing.isEmpty()) {
            for (PermissionSet ps : [SELECT Id, Name FROM PermissionSet WHERE Name IN :missing]) {
                PSIDS.put(ps.Name, ps.Id);
            }
        }
        return PSIDS;
    }

    private static void grantPS(User u, String[] psNames) {
        if (psNames == null) { return; }
        Map<String, Id> ids = psIds(psNames);
        Set<Id> have = new Set<Id>();
        for (PermissionSetAssignment a : [SELECT PermissionSetId FROM PermissionSetAssignment
                                          WHERE AssigneeId = :u.Id]) { have.add(a.PermissionSetId); }
        List<PermissionSetAssignment> add = new List<PermissionSetAssignment>();
        for (String n : psNames) {
            Id pid = ids.get(n);
            if (pid != null && !have.contains(pid)) {
                add.add(new PermissionSetAssignment(AssigneeId = u.Id, PermissionSetId = pid));
            }
        }
        if (!add.isEmpty()) { insert add; }
    }

    // ---------- SCRUM-509 Fixture: @testSetup + fixtureUser ----------
    // house SCRUM-442 Cause E (gemessen): ein CMOM-Insert (DiscountApprovalManager__c)
    // darf KEINE User-/PSA-Insert-DML in derselben Transaktion teilen — 'sf apex run
    // test' (CI Stage 3) erzwingt MIXED_DML_OPERATION. Alle User + PS-Zuweisungen
    // deshalb in @testSetup (eigene Transaktion, pro Methode zurueckgerollt; im
    // Test-Kontext kein License-Verbrauch). Testmethoden lesen per fixtureUser().
    // Config/Band weiterhin im runAs(ops1)-Kontext (SalesOps-PS), denn der Test-Runner
    // hat auf den neuen Objekten kein CRUD (gemessen 2026-12-06).
    @testSetup
    static void testSetup() {
        Profile p = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1];
        String[] roles = new String[] { 'rep1', 'mgr1', 'ops1', 'out1', 'fin1' };
        List<User> users = new List<User>();
        for (String role : roles) {
            String uname = 'scr509_' + role + '@scr509.example.invalid';
            users.add(new User(ProfileId = p.Id, LastName = 'SCRUM509Fixture',
                Alias = 's5' + role, Email = uname, Username = uname,
                EmailEncodingKey = 'UTF-8', LanguageLocaleKey = 'en_US',
                LocaleSidKey = 'en_US', TimeZoneSidKey = 'America/Los_Angeles'));
        }
        insert users;
        Map<String, Id> roleIds = new Map<String, Id>();
        for (User u : [SELECT Id, Username FROM User WHERE Username LIKE 'scr509_%']) {
            roleIds.put(u.Username.substringBetween('scr509_', '@'), u.Id);
        }
        Map<String, Id> psIds = new Map<String, Id>();
        for (PermissionSet ps : [SELECT Id, Name FROM PermissionSet]) {
            psIds.put(ps.Name, ps.Id);
        }
        List<PermissionSetAssignment> psa = new List<PermissionSetAssignment>();
        for (String role : roleIds.keySet()) {
            String[] names = new String[] { };
            if (role == 'rep1') {
                names = new String[] { 'SCRUM445_Discount_Read', 'SCRUM445_Discount_Owner',
                                       'SCRUM509_DiscountApproval_Rep',
                                       'SCRUM509_DiscountApproval_Write',
                                       'SCRUM442_TestObjectAccess',
                                       'SCRUM445_DirectManager_Read' };
            }
            else if (role == 'mgr1') {
                names = new String[] { 'SCRUM445_Discount_Read',
                                       'SCRUM509_DiscountApproval_Approver',
                                       'SCRUM509_DiscountApproval_Write',
                                       'SCRUM442_TestObjectAccess' };
            }
            else if (role == 'out1') {
                names = new String[] { 'SCRUM445_Discount_Read' };
            }
            else if (role == 'fin1') {
                names = new String[] { 'SCRUM509_DiscountApproval_Finance' };
            }
            else if (role == 'ops1') {
                names = new String[] { 'SCRUM509_DiscountApproval_SalesOps',
                                       'SCRUM509_DiscountApproval_Write',
                                       'SCRUM445_Discount_Read', 'SCRUM445_Discount_System',
                                       'SCRUM445_DirectManager_Read' };
            }
            for (String n : names) {
                psa.add(new PermissionSetAssignment(AssigneeId = roleIds.get(role),
                                                    PermissionSetId = psIds.get(n)));
            }
        }
        insert psa;
    }

    private static User fixtureUser(String role) {
        return [SELECT Id FROM User
                WHERE Username = :('scr509_' + role + '@scr509.example.invalid') LIMIT 1];
    }

    // Config/Band im ops1-Kontext (SalesOps-PS aus @testSetup); KEIN User-/PSA-Insert
    // in dieser Methode (house Cause E: CMOM-Transaktionen bleiben PSA-frei).
    private static Id mkConfigBand() {
        Id cfgId = null;
        System.runAs(fixtureUser('ops1')) {
            Discount_Approval_Config__c c = new Discount_Approval_Config__c(
                Reminder_Working_Days__c = 2, Escalation_Grace_Working_Days__c = 2,
                Reapproval_Amount_Change_Pct__c = 10);
            insert c;
            insert new Discount_Policy_Band__c(Config__c = c.Id, Band_Min_Amount__c = 0,
                No_Approval_Upto_Pct__c = 0, Manager_Upto_Pct__c = 15,
                Requires_HeadOfSales_Above__c = false);
            cfgId = c.Id;
        }
        return cfgId;
    }

    // ---- Rep ohne Approver-PS: kein Status-Edit, keine Entscheidung ----
    @isTest
    static void repWithoutApproverPS_cannotDecide() {
        User rep = fixtureUser('rep1');
        User mgr = fixtureUser('mgr1');
        // REP_PS traegt house-wide die Write-PS: gemessen scheitert der Trigger-Insert des
        // Antrags ohne sie im User-Kontext (FLS, house SCRUM-449). Entscheidungs-Integritaet
        // erzwangt deshalb der Controller-Guard, nicht die FLS — ein direkter Status-DML ist
        // gegen einen Write-PS-Traeger nicht aussagekraeftig und wurde daher entfernt.
        mkConfigBand();
        insert new DiscountApprovalManager__c(Rep__c = rep.Id, Manager__c = mgr.Id);

        Id oppId = null;
        System.runAs(rep) {
            Account a = new Account(Name = 'V509 fls rep');
            insert a;
            Opportunity o = new Opportunity(Name = 'FLS rep', AccountId = a.Id, StageName = 'Prospecting',
                                            CloseDate = Date.today().addMonths(3), Discount_in_Pct__c = 20,
                                            Discount_Reason__c = 'customer ask');
            insert o;
            oppId = o.Id;
        }
        Discount_Request__c req;
        System.runAs(fixtureUser('ops1')) {
            req = [SELECT Id FROM Discount_Request__c WHERE Opportunity__c = :oppId LIMIT 1][0];
        }

        // FLS-Positivpruefung im User-Kontext des Reps: describe spiegelt die FLS des
        // laufenden Users (Admin-Kontext wuerde immer true liefern und nichts prove).
        Boolean reasonUpdateable = false;
        System.runAs(rep) {
            reasonUpdateable = Opportunity.Discount_Reason__c.getDescribe().isUpdateable();
        }
        System.assertEquals(true, reasonUpdateable,
            'FLS: the Rep-PS grants edit on Opportunity.Discount_Reason__c (AC7 reason field).');

        Exception caught = null;
        System.runAs(rep) {
            try {
                DiscountApprovalController.decide(req.Id, true, 'self');
            } catch (DiscountApprovalService.DiscountApprovalException e) {
                caught = e;
            } catch (DmlException e) {
                caught = e;
            }
        }
        System.assert(caught != null,
            'FLS/Guards: a rep without the Approver-PS cannot decide (guard: not the current approver).');
        Discount_Request__c after;
        System.runAs(fixtureUser('ops1')) {
            after = [SELECT Status__c FROM Discount_Request__c WHERE Id = :req.Id LIMIT 1][0];
        }
        System.assertEquals('Pending', String.valueOf(after.Status__c),
            'FLS: the request stayed pending after the refused decision.');
    }

    // ---- Finance: Historie append-only (Guard-Trigger + FLS ohne Edit) ----
    @isTest
    static void finance_cannotEditHistory() {
        User fin = fixtureUser('fin1');
        mkConfigBand();
        Id oppId = null;
        System.runAs(mkUserWithPS('finowner', new String[] { 'SCRUM445_Discount_Read', 'SCRUM445_Discount_Owner', 'SCRUM509_DiscountApproval_Rep', 'SCRUM509_DiscountApproval_Write', 'SCRUM445_DirectManager_Read' })) {
            Account a = new Account(Name = 'V509 fls fin');
            insert a;
            Opportunity o = new Opportunity(Name = 'FLS fin', AccountId = a.Id, StageName = 'Prospecting',
                                            CloseDate = Date.today().addMonths(3), Discount_in_Pct__c = 20);
            insert o;
            oppId = o.Id;
        }
        Discount_Request__c req;
        System.runAs(fixtureUser('ops1')) {
            req = [SELECT Id FROM Discount_Request__c WHERE Opportunity__c = :oppId LIMIT 1][0];
        }
        List<Discount_Approval_Entry__c> entries;
        System.runAs(fixtureUser('ops1')) {
            entries = [SELECT Id FROM Discount_Approval_Entry__c
                       WHERE Request__c = :req.Id];
        }
        System.assertNotEquals(0, entries.size(), 'Fixture: the request carries history entries.');

        Boolean commentUpdateable = false;
        System.runAs(fin) {
            commentUpdateable = Discount_Approval_Entry__c.Comment__c.getDescribe().isUpdateable();
        }
        System.assertEquals(false, commentUpdateable,
            'FLS: Finance-PS grants read-only on the history (AC11).');

        Exception caught = null;
        System.runAs(fin) {
            Discount_Approval_Entry__c e = [SELECT Id, Comment__c FROM Discount_Approval_Entry__c
                                            WHERE Request__c = :req.Id LIMIT 1][0];
            e.Comment__c = 'tampered';
            try {
                update e;
            } catch (Exception ex) {   // TypeException (Objekt-FLS) oder DmlException (Guard-Trigger)
                caught = ex;
            }
        }
        System.assertNotEquals(null, caught,
            'AC11: the guard trigger rejects any update on the history — also for Finance.');
    }

    // ---- Sharing: OWD Private + Shares — Owner und Approver sehen, Fremder nicht ----
    @isTest
    static void sharing_ownerAndApproverSeeRequestForeignRepDoesNot() {
        User rep = fixtureUser('rep1');
        User mgr = fixtureUser('mgr1');
        User outsider = fixtureUser('out1');
        mkConfigBand();
        insert new DiscountApprovalManager__c(Rep__c = rep.Id, Manager__c = mgr.Id);

        Id oppId = null;
        System.runAs(rep) {
            Account a = new Account(Name = 'V509 fls shr');
            insert a;
            Opportunity o = new Opportunity(Name = 'FLS shr', AccountId = a.Id, StageName = 'Prospecting',
                                            CloseDate = Date.today().addMonths(3), Discount_in_Pct__c = 20);
            insert o;
            oppId = o.Id;
        }
        Discount_Request__c req;
        System.runAs(fixtureUser('ops1')) {
            req = [SELECT Id FROM Discount_Request__c WHERE Opportunity__c = :oppId LIMIT 1][0];
        }

        Integer ownerSees = 0;
        Integer approverSees = 0;
        Integer foreignSees = 0;
        System.runAs(rep) {
            ownerSees = [SELECT COUNT() FROM Discount_Request__c WHERE Id = :req.Id];
        }
        System.runAs(mgr) {
            approverSees = [SELECT COUNT() FROM Discount_Request__c WHERE Id = :req.Id];
        }
        try {
            System.runAs(outsider) {
                foreignSees = [SELECT COUNT() FROM Discount_Request__c WHERE Id = :req.Id];
            }
        } catch (Exception e) {
            foreignSees = 0;   // Objekt-FLS verweigert — ebenso gültiger Negativ-Nachweis
        }
        System.assertEquals(1, ownerSees, 'Sharing: the owner (rep) sees his own request.');
        System.assertEquals(1, approverSees, 'Sharing: the approver sees the request via the managed share.');
        System.assertEquals(0, foreignSees, 'Sharing: a foreign rep with Read-PS only sees nothing (OWD Private).');
    }
}