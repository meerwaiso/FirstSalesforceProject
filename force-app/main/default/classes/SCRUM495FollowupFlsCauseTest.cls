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

    /** Tracked teardown for every insert of this probe (TEST-SCRUM-495-* naming). */
    private static List<User> createdUsers = new List<User>();
    private static List<PermissionSetAssignment> createdPsas = new List<PermissionSetAssignment>();
    private static List<Account> createdAccounts = new List<Account>();
    private static List<Opportunity> createdOpps = new List<Opportunity>();

    private static void teardown() {
        delete createdOpps;
        delete createdAccounts;
        delete createdPsas;
        delete createdUsers;
        createdUsers = new List<User>();
        createdPsas = new List<PermissionSetAssignment>();
        createdAccounts = new List<Account>();
        createdOpps = new List<Opportunity>();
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
        createdUsers.add(u);
        return u;
    }

    /** Grant, tracking every PSA so teardown deletes exactly what was created. */
    private static void grantPS(User u, String[] psNames) {
        if (psNames == null) { return; }
        for (String psName : psNames) {
            PermissionSet ps = [SELECT Id FROM PermissionSet WHERE Name = :psName LIMIT 1];
            System.assertNotEquals(null, ps,
                'probe precondition: Permission Set ' + psName + ' must exist (fail, never pass vacuously).');
            PermissionSetAssignment psa = new PermissionSetAssignment(
                AssigneeId = u.Id, PermissionSetId = ps.Id);
            insert psa;
            createdPsas.add(psa);
        }
    }

    /** Account + Opportunity (Prospecting) as the 445 class seeds them. */
    private static Opportunity mkOpp(String name) {
        Account a = new Account(Name = 'TEST-SCRUM-495 fls ' + name);
        insert a;
        createdAccounts.add(a);
        Opportunity o = new Opportunity(
            Name = 'TEST-SCRUM-495 ' + name, AccountId = a.Id,
            StageName = 'Prospecting', CloseDate = Date.today().addMonths(3));
        insert o;
        createdOpps.add(o);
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
        }
        System.assert(caught != null,
            'without SCRUM459 grants the Closed Won update must fail like in Prod-Org '
            + '(if it passed, the FLS hypothesis is WRONG).');
        String msg = caught.getMessage();
        System.assert(msg.contains('Followup_Required__c'),
            'the Prod signature names Followup_Required__c — message was: ' + msg);
        System.assert(msg.contains('OpportunityFollowupMonitorTrigger'),
            'the Prod signature is carried by OpportunityFollowupMonitorTrigger — message was: ' + msg);
        teardown();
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
        Opportunity after = [SELECT Id, StageName FROM Opportunity WHERE Id = :opp.Id LIMIT 1][0];
        System.assertEquals('Closed Won', String.valueOf(after.StageName),
            'the Closed Won landed (positive half of the pair).');
        teardown();
    }
}
