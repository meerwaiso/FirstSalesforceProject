/**
 * [SCRUM-442] Account-Rollup — Rebuilder + Scheduler tests (AC5/AC6 data side).
 * [SCRUM-495] REWRITTEN per Architect decision 2026-11-30 (docs/SCRUM-495-design.md):
 *   - scope INJECTED via the @testVisible seam AccountSatisfactionRebuilder.processChunk
 *     (fix/SCRUM-495-account-rebuilder-seam) — the class never reads the org's Account
 *     stock and never fires the org-wide QueryLocator (the Prod-Org Drift Gate ran this
 *     class over the production Accounts; expectations derived from that stock moved
 *     with the org's data — SCRUM-482 ADR-2/ADR-3 fault, also SCRUM-367 below).
 *   - window injected as a fixture value; every assertion compares to THAT value,
 *     Date.today() no longer appears inside an assertion.
 *   - tracked teardown for every insert, naming prefix TEST-SCRUM-495-*.
 *
 *   TA1/AC5: seeded Account with closed Cases in the window -> avg (1 decimal),
 *            min, count, window start all set; the Ärger-formula reads the
 *            three states (Ärger / OK / Kein Daten) per the PO rule
 *            (avg < 3.0 OR min <= 2).
 *   TA2:     Idempotenz — second run touches 0 rows (house SCRUM-388/417).
 *   TA3:     Drift — a Case whose CloseDate left the window is no longer
 *            counted; an Account without any closed Case in the window gets
 *            avg=null, count=0 and reads 'Kein Daten' (PO-Decision: never
 *            satisfied, never Ärger-by-zero).
 *   TA4:     scoreValue() maps the Picklist API-Names (ADR-2), unknown -> null.
 *   Bulk:    the chunk loop is exercised with an explicit small chunk size.
 *
 * NON-ZERO GUARANTEE (Architect coverage warning, AGENTS.md zero-rule): every
 * criterion below is asserted against SEEDED records and the asserted counts
 * are > 0 — a row that matched nothing would fail, not pass silently.
 *
 * MIXED_DML SHAPE (Architect review 4, Cause E — measured to exhaustion):
 * `User` is a setup object, `PermissionSetAssignment` is not. Measured in CI
 * RunLocalTests on heads 17db169 and 9689e11: BOTH orders of "Account/Case
 * DML vs PSA insert" throw in one transaction. So the AC5/AC6 rollup proof —
 * which needs an Account — runs as an org user that ALREADY carries the
 * granting PS (a READ of PermissionSetAssignment, no PSA DML), and the FLS-
 * negative proof lives in the separate SCRUM442SatisfactionFlsTest class.
 *
 * The Case seeds carry AccountId via an UPDATE after the insert: measured 2026-10-10
 * (SCRUM442ProbeTest) a Standard User under runAs reports "fields being inaccessible
 * on Sobject Case" for an INSERT that carries AccountId (cross-object to Account),
 * while the same insert without it succeeds. SCRUM442_TestObjectAccess (test-local
 * Case+Account CRUD) resolves the cross-reference on the update.
 *
 * Everything created is deleted explicitly (tracked teardown) and also rolls back
 * with the test transaction.
 */
@isTest
private class SCRUM442AccountRollupTest {

    /** SCRUM-495 tracked teardown (house SCRUM477StageDaysReadTest: per-method
     * `List<T> created` + `delete created;` at the end of each method). */
    private static Account seedAccount(String tag) {
        Account a = new Account(Name = 'TEST-SCRUM-495 V442 ' + tag);
        insert a;
        return a;
    }

    /** A closed Case carrying a score, closed today. */
    private static Case seedClosedScored(Id accId, String score) {
        Case c = new Case(Subject = 'TEST-SCRUM-495 V442 rollup',
                          Status = 'Closed',
                          Ursache__c = 'TechnischerFehler',
                          Customer_Satisfaction__c = score);
        insert c;
        // The AccountId lookup is set by an UPDATE, not by the insert (measured
        // 2026-10-10, SCRUM442ProbeTest): see header.
        update new Case(Id = c.Id, AccountId = accId);
        return c;
    }

    private static User closer() {
        User u = SCRUM442TestFixtures.existingCloser('SCRUM442_Satisfaction_Write');
        System.assertNotEquals(null, u,
            'Cause E (measured): Account DML and PermissionSetAssignment DML cannot share one '
            + 'transaction in EITHER order, so this class runs as an org user that already '
            + 'carries SCRUM442_Satisfaction_Write. No such user -> the AC5/AC6 rollup proof '
            + 'is NOT exercisable (fail, never pass vacuously).');
        return u;
    }

    /** Fresh read of the seeded Account — the shape the QueryLocator hands to processChunk. */
    private static List<Account> fixtureScope(Id accId) {
        List<Account> scope = new List<Account>();
        for (Account a : [SELECT Id, Satisfaction_Durchdurch__c, Satisfaction_Min__c,
                                 Satisfaction_Anzahl__c, Satisfaction_Fenster_Start__c
                          FROM Account WHERE Id = :accId LIMIT 1]) {
            scope.add(a);
        }
        System.assertEquals(1, scope.size(),
            'fixture scope must hold exactly the seeded Account (fail, never pass vacuously).');
        return scope;
    }

    /** TA1: avg/min/count/window set, Ärger-state per the PO rule. */
    @isTest
    static void seededScores_produceAvgMinCountWindow() {
        User u = closer();
        List<Account> createdAccounts = new List<Account>();
        List<Case> createdCases = new List<Case>();
        System.runAs(u) {
            Account a = seedAccount('TA1');
            createdAccounts.add(a);
            // SCRUM-495: the window is a fixture parameter, pinned once. The
            // assertions below compare to THIS value, never to a re-evaluated
            // Date.today() — the verdict cannot move with the calendar.
            Date window = Date.today().addDays(-1);
            // Scores 2, 4, 5 -> avg 3.7 (11/3), min 2 -> 'Ärger' via min <= 2.
            createdCases.add(seedClosedScored(a.Id, 'Score_2'));
            createdCases.add(seedClosedScored(a.Id, 'Score_4'));
            createdCases.add(seedClosedScored(a.Id, 'Score_5'));
            AccountSatisfactionRebuilder.processChunk(window, fixtureScope(a.Id));

            Account after = [SELECT Id, Satisfaction_Durchdurch__c, Satisfaction_Min__c,
                                    Satisfaction_Anzahl__c, Satisfaction_Fenster_Start__c,
                                    Satisfaction_Arger__c
                             FROM Account WHERE Id = :a.Id LIMIT 1];
            System.assertEquals(3.7, after.Satisfaction_Durchdurch__c,
                'AC5: avg of 2,4,5 = 3.7 (1 decimal)');
            System.assertEquals(2.0, after.Satisfaction_Min__c, 'AC5: min = 2');
            System.assertEquals(3.0, after.Satisfaction_Anzahl__c,
                'AC5: NON-ZERO count = 3 (zero-rule guard)');
            System.assertEquals(window, after.Satisfaction_Fenster_Start__c,
                'AC6: the window the test INJECTED is visible on the record');
            System.assertEquals('Ärger', String.valueOf(after.Satisfaction_Arger__c),
                'AC5: min <= 2 -> currently Ärger (PO rule)');
        }
        // Teardown order: children first — deleting the Account while its Cases
        // are still attached answers DELETE_FAILED "associated with the following cases" (measured 2026-11-30).
        delete createdCases;
        delete createdAccounts;
    }

    /** TA1b: a satisfied customer reads OK, not Ärger. */
    @isTest
    static void satisfiedScores_readOK() {
        User u = closer();
        List<Account> createdAccounts = new List<Account>();
        List<Case> createdCases = new List<Case>();
        System.runAs(u) {
            Account a = seedAccount('TA1ok');
            createdAccounts.add(a);
            Date window = Date.today().addDays(-1);
            createdCases.add(seedClosedScored(a.Id, 'Score_4'));
            createdCases.add(seedClosedScored(a.Id, 'Score_5'));
            AccountSatisfactionRebuilder.processChunk(window, fixtureScope(a.Id));

            Account after = [SELECT Satisfaction_Durchdurch__c, Satisfaction_Min__c,
                                    Satisfaction_Anzahl__c, Satisfaction_Arger__c,
                                    Satisfaction_Fenster_Start__c
                             FROM Account WHERE Id = :a.Id LIMIT 1];
            System.assertEquals(4.5, after.Satisfaction_Durchdurch__c, 'avg 4.5');
            System.assertEquals(4.0, after.Satisfaction_Min__c, 'min 4');
            System.assertEquals(2.0, after.Satisfaction_Anzahl__c, 'count 2 (non-zero)');
            System.assertEquals('OK', String.valueOf(after.Satisfaction_Arger__c),
                'AC5: avg >= 3 and min > 2 -> OK');
            System.assertEquals(window, after.Satisfaction_Fenster_Start__c,
                'AC6: injected window visible');
        }
        // Teardown order: children first — deleting the Account while its Cases
        // are still attached answers DELETE_FAILED "associated with the following cases" (measured 2026-11-30).
        delete createdCases;
        delete createdAccounts;
    }

    /** TA2: idempotency — second run over the same fixture touches 0 rows. */
    @isTest
    static void secondRun_touchesZeroRows() {
        User u = closer();
        List<Account> createdAccounts = new List<Account>();
        List<Case> createdCases = new List<Case>();
        System.runAs(u) {
            Account a = seedAccount('TA2');
            createdAccounts.add(a);
            createdCases.add(seedClosedScored(a.Id, 'Score_1'));
            Date window = Date.today().addDays(-1);

            Integer before1 = AccountSatisfactionRebuilder.getUpdated();
            AccountSatisfactionRebuilder.processChunk(window, fixtureScope(a.Id));
            Integer first = AccountSatisfactionRebuilder.getUpdated() - before1;
            System.assertEquals(1, first,
                'SCRUM-495 fixture-scoped: exactly the ONE seeded Account was written '
                + '(was: assert first > 0 over the whole org stock).');

            Integer before2 = AccountSatisfactionRebuilder.getUpdated();
            AccountSatisfactionRebuilder.processChunk(window, fixtureScope(a.Id));
            Integer second = AccountSatisfactionRebuilder.getUpdated() - before2;
            System.assertEquals(0, second,
                'Idempotenz: second run without data change touches 0 rows (house 388/417)');
        }
        // Teardown order: children first — deleting the Account while its Cases
        // are still attached answers DELETE_FAILED "associated with the following cases" (measured 2026-11-30).
        delete createdCases;
        delete createdAccounts;
    }

    /**
     * TA3: window drift. With an injected window start AFTER the Cases'
     * CloseDate (today), the Cases are out of the window: avg/min null,
     * count 0, indicator 'Kein Daten' — never 'OK', never 'Ärger'.
     */
    @isTest
    static void windowDrift_noDataNeverSatisfied() {
        User u = closer();
        List<Account> createdAccounts = new List<Account>();
        List<Case> createdCases = new List<Case>();
        System.runAs(u) {
            Account a = seedAccount('TA3');
            createdAccounts.add(a);
            createdCases.add(seedClosedScored(a.Id, 'Score_1'));
            Date driftWindow = Date.today().addMonths(1);
            AccountSatisfactionRebuilder.processChunk(driftWindow, fixtureScope(a.Id));

            Account after = [SELECT Satisfaction_Durchdurch__c, Satisfaction_Min__c,
                                    Satisfaction_Anzahl__c, Satisfaction_Fenster_Start__c,
                                    Satisfaction_Arger__c
                             FROM Account WHERE Id = :a.Id LIMIT 1];
            System.assertEquals(null, after.Satisfaction_Durchdurch__c,
                'PO-Decision: no closed Case in the window -> NO average');
            System.assertEquals(null, after.Satisfaction_Min__c, 'no min either');
            System.assertEquals(0.0, after.Satisfaction_Anzahl__c, 'count reset to 0');
            System.assertEquals(driftWindow, after.Satisfaction_Fenster_Start__c,
                'the drifted, injected window is what the record shows');
            System.assertEquals('Kein Daten', String.valueOf(after.Satisfaction_Arger__c),
                'PO-Decision: reads Kein Daten, never satisfied, never Ärger-by-zero');
        }
        // Teardown order: children first — deleting the Account while its Cases
        // are still attached answers DELETE_FAILED "associated with the following cases" (measured 2026-11-30).
        delete createdCases;
        delete createdAccounts;
    }

    /** TA4: scoreValue maps the Picklist API-Names; unknown -> null. (pure function) */
    @isTest
    static void scoreValue_mapsApiNamesOnly() {
        System.assertEquals(1, AccountSatisfactionRebuilder.scoreValue('Score_1'));
        System.assertEquals(5, AccountSatisfactionRebuilder.scoreValue('Score_5'));
        System.assertEquals(null, AccountSatisfactionRebuilder.scoreValue('Score_6'),
            'unknown API-Name never counted');
        System.assertEquals(null, AccountSatisfactionRebuilder.scoreValue(null));
    }

    /** Bulk: explicit small chunk size -> every FIXTURE Account still processed. */
    @isTest
    static void smallChunks_processEveryAccount() {
        User u = closer();
        List<Account> createdAccounts = new List<Account>();
        List<Id> accIds = new List<Id>();
        System.runAs(u) {
            for (Integer i = 0; i < 5; i++) {
                Account seeded = seedAccount('chunk' + i);
                createdAccounts.add(seeded);
                accIds.add(seeded.Id);
            }
            Date window = Date.today().addDays(-1);
            Integer beforeProc = AccountSatisfactionRebuilder.getProcessed();
            // The chunk loop itself is reproduced over the fixture scope: 5 Accounts,
            // chunks of 2 -> three processChunk calls, like the production loop.
            for (Integer start = 0; start < accIds.size(); start += 2) {
                List<Account> chunk = new List<Account>();
                for (Integer j = start; j < Math.min(start + 2, accIds.size()); j++) {
                    chunk.add(fixtureScope(accIds[j]).get(0));
                }
                AccountSatisfactionRebuilder.processChunk(window, chunk);
            }
            System.assertEquals(5, AccountSatisfactionRebuilder.getProcessed() - beforeProc,
                'SCRUM-495: exactly the 5 fixture Accounts were processed — no org stock');
            for (Account a : [SELECT Id, Satisfaction_Anzahl__c, Satisfaction_Fenster_Start__c
                                     FROM Account WHERE Id IN :accIds]) {
                System.assertEquals(0.0, a.Satisfaction_Anzahl__c,
                    'every chunked Account got its fields written');
                System.assertEquals(window, a.Satisfaction_Fenster_Start__c,
                    'window written in every chunk');
            }
        }
        delete createdAccounts;
    }
}
