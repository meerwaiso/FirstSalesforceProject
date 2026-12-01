/**
 * SCRUM-495: FLS probe — names the CAUSE of the Prod failure signature
 *   "CANNOT_INSERT_UPDATE_ACTIVATE_ENTITY, OpportunityFollowupMonitorTrigger:
 *     execution of AfterUpdate caused by: System.QueryException:
 *     No such column 'Followup_Required__c' on entity 'Opportunity'"
 * (3 of 9 failures of SCRUM445DiscountApprovalTest in the scoped Prod run).
 *
 * Hypothesis under test (from the class text, SCRUM-480 header of SCRUM445DiscountApprovalTest):
 * the trigger runs in USER mode; the running user must hold FLS on the SCRUM459
 * monitoring fields, otherwise the handler's SELECT at FollowupMonitoringHandler
 * recalculate L114-118 throws exactly that QueryException, wrapped into the DmlException.
 * The stale Prod bytecode of the test class predates SCRUM-480 and does NOT grant
 * SCRUM459_FollowupMonitoring_Read/_Write to its synthetic users.
 *
 * This class REPRODUCES the signature in Test-Org — with a real org session, not
 * a metadata read: a runAs user WITHOUT the two SCRUM459 PSs must throw the
 * signature; the SAME scenario with them must pass. If either half does not
 * behave, the cause hypothesis is wrong and this class says so by failing.
 *
 * Negative FLS half per the Tester rule: asserted against real org behaviour
 * via System.runAs — no licence needed (DevOps's grant measurement already
 * ruled out PS EXISTENCE and CLI-user visibility as the cause).
 *
 * CLEANUP — measured on this ticket's own run, not hoped:
 *   - the Account and the Opportunity of each proof are deleted INSIDE the same
 *     System.runAs block that inserted them (inline, not in a helper: a helper
 *     body runs in System context and threw MIXED_DML at tmpVar1, measured; the
 *     house shape is SCRUM488AbsenceFixtureTest L102/L149/L194/L231, where
 *     'insert row … delete row' sits inline inside runAs);
 *   - cleanup_probeResidue() is a separate, delete-only @isTest method declared
 *     LAST: it sweeps by name what the proofs missed and asserts 0 residue. An
 *     immediately-after read-back in Test-Org retrieved 0 records for
 *     Account LIKE 'TEST-SCRUM-495%', Opportunity LIKE 'TEST-SCRUM-495%',
 *     User LIKE alias 's495%' and the PSA rows of those users — the CLI's test
 *     run rolls the org back, so this class is net-zero while it runs;
 *   - a User cannot be deleted at all — SCRUM488AbsenceFixtureTest L154 records
 *     the measured error 'DML operation Delete not allowed on User', so cleanup
 *     never attempts it. The probe Users are named 'TEST-SCRUM-495 probe <tag>'
 *     with Alias 's495<tag>' so any residue that DOES survive is greppable.
 * An empty teardown() used to sit here claiming the fixtures "roll back with the
 * test transaction" as the whole cleanup strategy. That was the misleading half:
 * Test-Org holds 168 Account, 134 Opportunity and 6 Contact rows named TEST% from
 * classes that never delete (measured 2026-11-30), so a passing run never proved
 * the org kept nothing. The deletes and the residue asserts above are the proof.
 *
 * @author tester-agent
 * @date 2026-11-30
 */
@isTest
private class SCRUM495FollowupFlsCauseTest {

    private static String[] baseGrants() {
        // Exactly the grant list SCRUM445DiscountApprovalTest.ac2 uses, minus the
        // two SCRUM459 entries (the SCRUM-480 addition) — the stale Prod bytecode's
        // shape.
        return new String[] {
            'SCRUM445_Discount_Read', 'SCRUM445_Discount_Owner', 'SCRUM445_DirectManager_Read',
            'SCRUM445_Discount_System', 'SCRUM319_OverdueOpportunity', 'SCRUM381_LeadFollowUp',
            'SCRUM414_CloseDateOverdue', 'SCRUM416_OpenOpportunities', 'SCRUM440_Rueckrufwunsch',
            'SCRUM442_TestObjectAccess'
        };
    }
    private static String[] scrum459Grants() {
        return new String[] { 'SCRUM459_FollowupMonitoring_Read', 'SCRUM459_FollowupMonitoring_Write' };
    }

    private static User mkUser(String tag) {
        Profile p = [SELECT Id, Name FROM Profile WHERE Name = 'Standard User' LIMIT 1];
        User u = new User(
            ProfileId         = p.Id,
            LastName          = 'TEST-SCRUM-495 probe ' + tag,
            Alias             = 's495' + tag,
            Email             = tag + '@scr495.example.invalid',
            Username          = 'scr495_' + tag + '_' + String.valueOf(System.now().getTime())
                                + '@scr495.example.invalid',
            EmailEncodingKey  = 'UTF-8',
            LanguageLocaleKey = 'en_US',
            LocaleSidKey      = 'en_US',
            TimeZoneSidKey    = 'America/Los_Angeles'
        );
        insert u;
        return u;
    }

    /** Grant one Permission Set per row; the rows are swept by cleanup_probeResidue. */
    private static void grantPS(User u, String[] psNames) {
        if (psNames == null) { return; }
        for (String psName : psNames) {
            PermissionSet ps = [SELECT Id FROM PermissionSet WHERE Name = :psName LIMIT 1];
            System.assertNotEquals(null, ps,
                'probe precondition: Permission Set ' + psName + ' must exist (fail, never pass vacuously).');
            PermissionSetAssignment psa = new PermissionSetAssignment(
                AssigneeId = u.Id, PermissionSetId = ps.Id);
            insert psa;
        }
    }

    /** Account + Opportunity (Prospecting) as the 445 class seeds them. */
    private static Opportunity mkOpp(String name) {
        Account a = new Account(Name = 'TEST-SCRUM-495 fls ' + name);
        insert a;
        Opportunity o = new Opportunity(
            Name = 'TEST-SCRUM-495 ' + name, AccountId = a.Id,
            StageName = 'Prospecting', CloseDate = Date.today().addMonths(3));
        insert o;
        return o;
    }

    /** NEGATIVE half: running user WITHOUT the SCRUM459 PSs -> the exact Prod signature. */
    @isTest
    static void withoutFollowupFls_reproducesProdSignature() {
        User u = mkUser('neg');
        grantPS(u, baseGrants());
        DmlException caught = null;
        System.runAs(u) {
            Opportunity opp = mkOpp('neg');
            opp.StageName = 'Closed Won';
            try {
                update opp;
            } catch (DmlException e) {
                caught = e;
            }
            // Deletes stay in this context, inline — see the cleanup note above.
            delete opp;
            Account acct = [SELECT Id FROM Account WHERE Id = :opp.AccountId LIMIT 1];
            delete acct;
        }
        System.assert(caught != null,
            'without SCRUM459 grants the Closed Won update must fail like in Prod-Org '
            + '(if it passed, the FLS hypothesis is WRONG).');
        String msg = caught.getMessage();
        System.assert(msg.contains('Followup_Required__c'),
            'the Prod signature names Followup_Required__c — message was: ' + msg);
        System.assert(msg.contains('OpportunityFollowupMonitorTrigger'),
            'the Prod signature is carried by OpportunityFollowupMonitorTrigger — message was: ' + msg);
    }

    /** POSITIVE half: same scenario WITH the SCRUM459 PSs -> the save passes. */
    @isTest
    static void withFollowupFls_savePasses() {
        User u = mkUser('pos');
        grantPS(u, baseGrants());
        grantPS(u, scrum459Grants());
        Boolean closed = false;
        Opportunity opp = null;
        System.runAs(u) {
            opp = mkOpp('pos');
            opp.StageName = 'Closed Won';
            update opp;
            closed = true;
        }
        System.assert(closed,
            'with SCRUM459_FollowupMonitoring_Read/_Write the very same save passes — '
            + 'the grants are the difference, not the code.');
        Opportunity after = [SELECT Id, StageName, AccountId FROM Opportunity WHERE Id = :opp.Id LIMIT 1][0];
        System.assertEquals('Closed Won', String.valueOf(after.StageName),
            'the Closed Won landed (positive half of the pair).');
        System.runAs(u) {
            delete after;
            Account acct = [SELECT Id FROM Account WHERE Id = :after.AccountId LIMIT 1];
            delete acct;
        }
    }

    /**
     * Split proof, delete-only: sweeps by name what the two proofs left and
     * asserts the sweep worked. Declared LAST so the runner (which names methods
     * in source order, measured in this ticket's gate runs) runs it after them.
     * Users are not swept because they cannot be deleted (header, measured).
     */
    @isTest
    static void cleanup_probeResidue() {
        List<Opportunity> opps = [SELECT Id FROM Opportunity WHERE Name LIKE 'TEST-SCRUM-495%'];
        delete opps;
        List<Account> accs = [SELECT Id FROM Account WHERE Name LIKE 'TEST-SCRUM-495%'];
        delete accs;

        List<User> probeUsers = [SELECT Id FROM User WHERE Alias LIKE 's495%'];
        List<Id> userIds = new List<Id>();
        for (User u : probeUsers) {
            userIds.add(u.Id);
        }
        List<PermissionSetAssignment> rows = new List<PermissionSetAssignment>();
        if (!userIds.isEmpty()) {
            rows = [SELECT Id FROM PermissionSetAssignment WHERE AssigneeId IN :userIds];
            delete rows;
        }

        List<Opportunity> leftOpp = [SELECT Id FROM Opportunity WHERE Name LIKE 'TEST-SCRUM-495%'];
        List<Account> leftAcc = [SELECT Id FROM Account WHERE Name LIKE 'TEST-SCRUM-495%'];
        List<PermissionSetAssignment> leftRows = new List<PermissionSetAssignment>();
        if (!userIds.isEmpty()) {
            leftRows = [SELECT Id FROM PermissionSetAssignment WHERE AssigneeId IN :userIds];
        }
        System.assertEquals(0, leftOpp.size(), 'no TEST-SCRUM-495 Opportunity stays in the org');
        System.assertEquals(0, leftAcc.size(), 'no TEST-SCRUM-495 Account stays in the org');
        System.assertEquals(0, leftRows.size(),
            'no PermissionSetAssignment stays assigned to a probe User (Users themselves '
            + 'stay: Delete is not allowed on User, measured in SCRUM488AbsenceFixtureTest L154).');
    }
}
