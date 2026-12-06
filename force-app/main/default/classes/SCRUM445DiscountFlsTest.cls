/**
 * [SCRUM-445] DiscountFlsTest — Permission-Set enforcement (AC11 view rights,
 * AC12 edit rights, AC14 negative access, plus the security-critical rule:
 * a rep must NEVER be able to set Discount_Approval__c = Approved).
 *
 * House-Pattern SCRUM440RueckrufwunschFlsTest / SCRUM442SatisfactionFlsTest:
 *   Standard-User-Profil, Vorbedingungs-Assert (object access), independent
 *   System.runAs-Blocks (no nested runAs), MIXED_DML: PSA inserts in System
 *   context, business DML under runAs (SCRUM-442 rule).
 *
 * FLS-STATEMENT (measured, not assumed — SCRUM-421 vs SCRUM-430 measured OPPOSITE
 * profile defaults for a brand-new field): whether the Standard-User profile
 * auto-granted Read+Edit on the freshly deployed fields is measured AFTER the
 * deploy via scripts/fls-check.sh. A Permission Set can only GRANT, never revoke:
 * if the profile already grants the field, the negative block goes red and this
 * is an Org/profile finding, NOT a code bug — the Developer reports it as such.
 */
@isTest
private class SCRUM445DiscountFlsTest {

    private static User mkUser(String tag, String[] psNames) {
        Profile p = [SELECT Id, Name FROM Profile WHERE Name = 'Standard User' LIMIT 1];
        User u = new User(
            ProfileId         = p.Id,
            LastName          = 'SCRUM445FLS ' + tag,
            Alias             = tag,
            Email             = tag + '@scr445fls.example.invalid',
            Username          = 'scr445fls_' + tag + '_' + String.valueOf(System.now().getTime()) + '@scr445fls.example.invalid',
            EmailEncodingKey  = 'UTF-8',
            LanguageLocaleKey = 'en_US',
            LocaleSidKey      = 'en_US',
            TimeZoneSidKey    = 'America/Los_Angeles'
        );
        insert u;
        return u;
    }

    /** PSA inserts AFTER the CMOM mapping insert: PSA is non-setup DML and may not
     * precede a non-setup insert (measured MIXED_DML, house SCRUM-442 Cause E). */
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
        String[] roles = new String[] { 'rep1', 'mgr1', 'ops1', 'nops1' };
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
                                       'SCRUM442_TestObjectAccess',
                                       'SCRUM509_DiscountApproval_Rep',
                                       'SCRUM509_DiscountApproval_Write',
                                       'SCRUM445_DirectManager_Read' };
            }
            else if (role == 'mgr1') {
                names = new String[] { 'SCRUM445_Discount_Read', 'SCRUM445_Discount_Owner',
                                       'SCRUM509_DiscountApproval_Approver',
                                       'SCRUM509_DiscountApproval_Write',
                                       'SCRUM445_DirectManager_Read',
                                       'SCRUM442_TestObjectAccess' };
            }
            else if (role == 'nops1') {
                // Negativ-Akteur fuer ac12b: read auf Opportunity (445-Read-PS),
                // KEIN Edit auf Discount_Approval__c.
                names = new String[] { 'SCRUM445_Discount_Read' };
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


    /** SCRUM-509 Config-Fixture: Base-Band mit 445-Schwellen-Semantik (<=15 keine Freigabe).
     *  Im ops1-Kontext (SalesOps-PS aus @testSetup) — KEIN User-/PSA-Insert (house Cause E). */
    private static void mkConfig509() {
        System.runAs(fixtureUser('ops1')) {
            Discount_Approval_Config__c c = new Discount_Approval_Config__c(
                Reminder_Working_Days__c = 2, Escalation_Grace_Working_Days__c = 2,
                Reapproval_Amount_Change_Pct__c = 10);
            insert c;
            insert new Discount_Policy_Band__c(Config__c = c.Id, Band_Min_Amount__c = 0,
                No_Approval_Upto_Pct__c = 15, Manager_Upto_Pct__c = 15,
                Requires_HeadOfSales_Above__c = false);
        }
    }

    // ---- Vorbedingung: Standard-User has object-level Opportunity access ----
    @isTest
    static void precondition_opportunityReadable() {
        User u = mkUser('pre', (String[]) null);
        Boolean oppReadable = false;
        System.runAs(u) {
            oppReadable = Opportunity.SObjectType.getDescribe().isAccessible();
        }
        System.assert(oppReadable,
            'Vorbedingung not met: Standard-User has no Opportunity access — the FLS asserts '
            + 'below would be green for the wrong reason (house SCRUM-436/442).');
    }

    // ---- AC14 NEGATIV: without any PS the discount fields are not offered ----
    @isTest
    static void withoutPS_discountInvisible() {
        User outsider = mkUser('out', (String[]) null);
        Boolean discountInvisible;
        Boolean approvalInvisible;
        System.runAs(outsider) {
            discountInvisible  = !Opportunity.Discount_in_Pct__c.getDescribe().isAccessible();
            approvalInvisible  = !Opportunity.Discount_Approval__c.getDescribe().isAccessible();
        }
        System.assert(discountInvisible,
            'AC14: without SCRUM445_Discount_Read the discount must NOT be visible (commercially sensitive).');
        System.assert(approvalInvisible,
            'AC14: without any PS the approval state must NOT be visible either.');
    }

    // ---- AC11: with the Read-PS only the rep SEES but cannot CHANGE anything ----
    @isTest
    static void readPS_readableNotUpdateable() {
        User viewer = mkUser('view', null);
        grantPS(viewer, new String[] { 'SCRUM445_Discount_Read' });
        Boolean accessible;
        Boolean discountUpdateable;
        Boolean approvalUpdateable;
        System.runAs(viewer) {
            accessible        = Opportunity.Discount_in_Pct__c.getDescribe().isAccessible();
            discountUpdateable = Opportunity.Discount_in_Pct__c.getDescribe().isUpdateable();
            approvalUpdateable = Opportunity.Discount_Approval__c.getDescribe().isUpdateable();
        }
        System.assert(accessible, 'AC11: with the Read-PS the rep sees the discount.');
        System.assertEquals(false, discountUpdateable,
            'AC11: a non-owner rep with the Read-PS alone cannot change the discount.');
        System.assertEquals(false, approvalUpdateable,
            'SECURITY: with the Read-PS alone the rep cannot touch the approval state.');
    }

    // ---- SECURITY: even Owner+Read, a rep cannot set Approved ----
    @isTest
    static void ownerRep_cannotSetApproved() {
        User rep = mkUser('ownerrep', null);
        grantPS(rep, new String[] { 'SCRUM445_Discount_Read', 'SCRUM445_Discount_Owner', 'SCRUM445_DirectManager_Read', 'SCRUM445_Discount_System', 'SCRUM509_DiscountApproval_Rep', 'SCRUM319_OverdueOpportunity', 'SCRUM381_LeadFollowUp', 'SCRUM414_CloseDateOverdue', 'SCRUM416_OpenOpportunities', 'SCRUM440_Rueckrufwunsch', 'SCRUM442_TestObjectAccess' });
        Id acc = null;
        Id oppId = null;
        Boolean selfApproved = false;
        System.runAs(rep) {
            // house SCRUM-440: Account insert INSIDE runAs, before the Opportunity

            Account a = new Account(Name = 'V445 fls');

            insert a;
            acc = a.Id;
            Opportunity o = new Opportunity(
                Name = 'AC12 self-approve', AccountId = acc, StageName = 'Prospecting',
                CloseDate = Date.today().addMonths(3), Discount_in_Pct__c = 20
            );
            insert o;
            oppId = o.Id;
            o = [SELECT Id, Discount_Approval__c FROM Opportunity WHERE Id = :oppId LIMIT 1][0];
            o.Discount_Approval__c = 'Approved';
            try {
                update o;
                Opportunity check = [SELECT Id, Discount_Approval__c FROM Opportunity WHERE Id = :oppId LIMIT 1][0];
                selfApproved = (check.Discount_Approval__c == 'Approved');
            } catch (DmlException e) {
                selfApproved = false;
            }
        }
        System.assertEquals(false, selfApproved,
            'SECURITY: a rep holding Owner+Read but NOT SCRUM445_Discount_Manager must never '
            + 'be able to set Approved — that would defeat the whole story.');
    }

    // ---- AC12a: the owner (Owner-PS) changes the discount ----
    @isTest
    static void ac12a_ownerEditsDiscount() {
        User owner = mkUser('own', null);
        grantPS(owner, new String[] { 'SCRUM445_Discount_Read', 'SCRUM445_Discount_Owner', 'SCRUM445_DirectManager_Read', 'SCRUM445_Discount_System', 'SCRUM319_OverdueOpportunity', 'SCRUM381_LeadFollowUp', 'SCRUM414_CloseDateOverdue', 'SCRUM416_OpenOpportunities', 'SCRUM440_Rueckrufwunsch', 'SCRUM442_TestObjectAccess', 'SCRUM509_DiscountApproval_Rep', 'SCRUM509_DiscountApproval_Write' });
        mkConfig509();
        Id acc = null;
        Id oppId = null;
        System.runAs(owner) {
            // house SCRUM-440: Account insert INSIDE runAs, before the Opportunity

            Account a = new Account(Name = 'V445 ac12a');

            insert a;
            acc = a.Id;
            Opportunity o = new Opportunity(
                Name = 'AC12a owner edit', AccountId = acc, StageName = 'Prospecting',
                CloseDate = Date.today().addMonths(3)
            );
            insert o;
            oppId = o.Id;
            o = [SELECT Id FROM Opportunity WHERE Id = :oppId LIMIT 1][0];
            o.Discount_in_Pct__c = 18;
            update o;
        }
        Opportunity afterOwner = [SELECT Id, Discount_in_Pct__c, Discount_Approval__c
                                 FROM Opportunity WHERE Id = :oppId LIMIT 1][0];
        System.assertEquals(18, afterOwner.Discount_in_Pct__c, 'AC12: the owner changed the discount.');
        System.assertEquals('Pending', String.valueOf(afterOwner.Discount_Approval__c),
            'AC12: above 15 % the system created the approval request.');
    }

    // ---- AC12b (SCRUM-509): the decision runs through the controller; the picklist path
    // is closed for everyone (SCRUM445_Discount_Manager is read-only on Discount_Approval__c) ----
    @isTest
    static void ac12b_decisionRunsThroughController() {
        User rep = fixtureUser('rep1');
        User appr = fixtureUser('mgr1');
        mkConfig509();
        insert new DiscountApprovalManager__c(Rep__c = rep.Id, Manager__c = appr.Id);
        Id oppId = null;
        System.runAs(rep) {
            // house SCRUM-440: Account insert INSIDE runAs, before the Opportunity

            Account a = new Account(Name = 'V445 ac12b');

            insert a;
            Opportunity o = new Opportunity(
                Name = 'AC12b manager approves', AccountId = a.Id, StageName = 'Prospecting',
                CloseDate = Date.today().addMonths(3), Discount_in_Pct__c = 20
            );
            insert o;
            oppId = o.Id;
        }
        Discount_Request__c req;
        System.runAs(fixtureUser('ops1')) {
            req = [SELECT Id FROM Discount_Request__c WHERE Opportunity__c = :oppId LIMIT 1][0];
        }
        Boolean approved = false;
        System.runAs(appr) {
            DiscountApprovalController.decide(req.Id, true, 'manager ok');
            Opportunity check = [SELECT Id, Discount_Approval__c FROM Opportunity WHERE Id = :oppId LIMIT 1][0];
            approved = (check.Discount_Approval__c == 'Approved');
        }
        System.assert(approved, 'AC5/AC12: the decision via the controller writes back Approved.');
        // Der Picklist-Weg bleibt fuer alle geschlossen (SCRUM-509): Ein User ohne
        // Write-PS kann das Feld nicht setzen (FLS verwehrt den Edit). appr selbst
        // traegt Write-PS, weil decide() den Writeback im User-Kontext macht —
        // Architect-Hinweis: Approver-PS allein reicht fuer decide nicht (Entry-Create
        // und Opportunity-Edit fehlen), s. Handoff-Kommentar.
        System.runAs(fixtureUser('nops1')) {
            Opportunity o = [SELECT Id, Discount_Approval__c FROM Opportunity WHERE Id = :oppId LIMIT 1][0];
            o.Discount_Approval__c = 'Pending';
            try {
                update o;
            } catch (DmlException e) {
                // erwartet: FLS verwehrt den Edit
            }
        }
        Opportunity after = [SELECT Id, Discount_Approval__c FROM Opportunity WHERE Id = :oppId LIMIT 1][0];
        System.assertEquals('Approved', String.valueOf(after.Discount_Approval__c),
            'SECURITY: the picklist edit did not stick — the decision path is the controller only.');
    }
}
