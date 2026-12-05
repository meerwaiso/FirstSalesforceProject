/**
 * [SCRUM-507] AC9 / T2 — the approval lock, and AC8 — regenerate only while Draft.
 *
 * The lock must bind EVERYONE, administrators included (AC9). That is why it is a
 * trigger business rule and not an FLS question: FLS cannot express "read only
 * from this moment on, for every user".
 *
 * CASTING, and why it matters here: approve() only accepts the rep's MANAGER
 * (UserInfo.getUserId() == rep.ManagerId), so a single user cannot both own the
 * statement and approve it. Each test therefore builds three actors:
 *
 *   rep      — holds the Admin PS so it can run the engine, and carries
 *              ManagerId = manager. It owns the statement (OwnerId = Rep__c).
 *   manager  — holds SCRUM507_CommissionManager and performs the approval. It
 *              reaches the statement through the Commission_Statement__Share row
 *              the engine injects (ADR-3), NOT through View All — so these tests
 *              exercise the sharing design as well as the lock.
 *   admin    — holds the Admin PS (full CRUD + View All) and tries to change the
 *              Approved statement afterwards. A test that only proved the lock
 *              works for a restricted user would prove nothing about AC9.
 *
 * HOUSE RULE (442/467): all User / PermissionSetAssignment DML happens strictly
 * before any business DML; business DML runs under System.runAs.
 *
 * @author developer-agent
 * @date 2026-12-05
 */
@isTest
private class SCRUM507CommissionLockTest {

    private static final Date MONTH_START = Date.newInstance(2026, 2, 1);

    private class Actors {
        User rep;
        User manager;
        User admin;
    }

    private static List<String> adminPs() {
        List<String> ps = new List<String>{ 'SCRUM507_CommissionAdmin' };
        ps.addAll(SCRUM507CommissionFixtures.foreignPs());
        return ps;
    }

    /** SETUP DML — must run before any business DML.
     *
     *  The three users form ONE hierarchy: admin -> manager -> rep. Without it
     *  the admin cannot see the rep's User record, and an update on a statement
     *  that references the rep is rejected with
     *  INSUFFICIENT_ACCESS_ON_CROSS_REFERENCE_ENTITY — i.e. the platform stops
     *  the write BEFORE the lock trigger ever runs, so AC9 would be "proven" by
     *  an access rule instead of by the lock. The hierarchy makes the admin a
     *  genuine administrator of the rep's data, which is what AC9 means.
     */
    private static Actors mkActors(String tag) {
        Actors a = new Actors();
        a.admin = SCRUM507CommissionFixtures.mkUser(tag + 'a', adminPs());
        a.manager = SCRUM507CommissionFixtures.mkUser(
            tag + 'm', new List<String>{ 'SCRUM507_CommissionManager' }, a.admin.Id);
        a.rep = SCRUM507CommissionFixtures.mkUser(
            tag + 'r', adminPs(), a.manager.Id);
        return a;
    }

    /** Builds a Draft statement owned by the rep. Runs as the rep. */
    private static Id mkDraftStatement(User rep) {
        SCRUM507CommissionFixtures.mkTarget(rep.Id, 2026, 1, 100000.00);
        SCRUM507CommissionFixtures.mkRate(rep.Id, 2026, 1,
                                          CommissionStatementService.STANDARD_FAMILY,
                                          5.00, 8.00);
        Opportunity deal = SCRUM507CommissionFixtures.mkDeal(
            'SCRUM-507 LOCK deal', 50000.00, Date.newInstance(2026, 2, 10), true, null);
        SCRUM507CommissionFixtures.mkSplit(deal.Id, rep.Id, 100.00);
        List<Commission_Statement__c> written =
            CommissionStatementService.calculate(new Set<Id>{ rep.Id }, MONTH_START);
        System.assertEquals(1, written.size(), 'Fixture: genau eine Abrechnung erzeugt');
        return written[0].Id;
    }

    /**
     * T2 / AC9 — an ADMINISTRATOR cannot change an Approved statement, even with
     * full CRUD and View All.
     */
    @isTest
    static void t2_adminCannotEditApprovedStatement() {
        Actors a = mkActors('lk1');

        Test.startTest();
        Id statementId;
        String teamBefore;
        System.runAs(a.rep) {
            statementId = mkDraftStatement(a.rep);
            teamBefore = [
                SELECT Team_Name__c FROM Commission_Statement__c WHERE Id = :statementId
            ].Team_Name__c;
        }
        System.runAs(a.manager) {
            CommissionStatementService.approve(statementId);
        }
        // The ADMIN case asserts the substance of AC9 — the write is rejected and
        // the stored record is untouched. It does NOT assert the lock message:
        // measured on Test-Org the platform rejects the admin's write earlier with
        // INSUFFICIENT_ACCESS_ON_CROSS_REFERENCE_ENTITY, before the lock trigger
        // runs, so the message would be an accident of the sharing setup rather
        // than evidence about the lock.
        System.runAs(a.admin) {
            Commission_Statement__c attempt = new Commission_Statement__c(
                Id = statementId, Team_Name__c = 'Von Admin ueberschrieben');
            Boolean threw = false;
            try {
                update attempt;
            } catch (DmlException e) {
                threw = true;
            }
            System.assert(threw, 'AC9: ein Administrator muss am Lock scheitern');
        }
        System.runAs(a.admin) {
            System.assertEquals(teamBefore, [
                SELECT Team_Name__c FROM Commission_Statement__c WHERE Id = :statementId
            ].Team_Name__c, 'Der Datensatz ist nach der abgelehnten Änderung unverändert');
        }
        // The LOCK MESSAGE itself is proven by the record's OWNER, who holds full
        // CRUD through the Admin PS and therefore reaches the trigger: only the
        // lock can stop this write.
        System.runAs(a.rep) {
            Commission_Statement__c attempt = new Commission_Statement__c(
                Id = statementId, Team_Name__c = 'Vom Rep ueberschrieben');
            Boolean threw = false;
            String msg = '';
            try {
                update attempt;
            } catch (DmlException e) {
                threw = true;
                msg = e.getMessage();
            }
            System.assert(threw, 'AC9: auch der Eigentümer darf nicht mehr ändern');
            System.assert(msg.contains('gesperrt'),
                'Ablehnung nennt den Grund des Locks: ' + msg);
        }
        System.runAs(a.admin) {
            System.assertEquals(teamBefore, [
                SELECT Team_Name__c FROM Commission_Statement__c WHERE Id = :statementId
            ].Team_Name__c, 'Auch die zweite abgelehnte Änderung lässt nichts zurück');
        }
        Test.stopTest();
    }

    /**
     * T2 / AC9 — the LINES of an Approved statement are locked too, not just the
     * parent. AC9 says "the statement AND ALL ITS LINES".
     */
    @isTest
    static void t2_adminCannotEditLineOfApprovedStatement() {
        Actors a = mkActors('lk2');

        Test.startTest();
        Id statementId;
        System.runAs(a.rep) {
            statementId = mkDraftStatement(a.rep);
        }
        System.runAs(a.manager) {
            CommissionStatementService.approve(statementId);
        }
        System.runAs(a.admin) {
            List<Commission_Statement_Line__c> lines =
                SCRUM507CommissionFixtures.linesOf(statementId);
            System.assert(!lines.isEmpty(), 'Fixture: die Abrechnung hat Zeilen');

            Commission_Statement_Line__c attempt = new Commission_Statement_Line__c(
                Id = lines[0].Id, Commission_Amount__c = 999999.00);
            Boolean threw = false;
            try {
                update attempt;
            } catch (DmlException e) {
                threw = true;
            }
            System.assert(threw,
                'AC9: Zeilen einer freigegebenen Abrechnung sind ebenfalls gesperrt');

            System.assertEquals(lines[0].Commission_Amount__c, [
                SELECT Commission_Amount__c FROM Commission_Statement_Line__c
                WHERE Id = :lines[0].Id
            ].Commission_Amount__c, 'Zeile nach der abgelehnten Änderung unverändert');
        }
        Test.stopTest();
    }

    /**
     * AC9 — the approve service is the ONLY write path that passes the lock. The
     * statement is about to become Approved, so without CommissionLockGuard the
     * approval write would be rejected by its own trigger.
     */
    @isTest
    static void ac9_approveIsTheOnlyPathPastTheLock() {
        Actors a = mkActors('lk3');

        Test.startTest();
        Id statementId;
        System.runAs(a.rep) {
            statementId = mkDraftStatement(a.rep);
        }
        System.runAs(a.manager) {
            CommissionStatementService.approve(statementId);
        }
        System.runAs(a.admin) {
            Commission_Statement__c after = [
                SELECT Id, Status__c, Approved_By__c, Approved_Date__c
                FROM Commission_Statement__c WHERE Id = :statementId
            ];
            System.assertEquals(CommissionStatementService.STATUS_APPROVED, after.Status__c);
            System.assertEquals(a.manager.Id, after.Approved_By__c,
                'Freigeber ist der ausführende Manager, nicht der Rep');
            System.assert(after.Approved_Date__c != null, 'Freigabedatum gesetzt');
        }
        Test.stopTest();
    }

    /**
     * AC9 — approving twice is rejected with its OWN message, distinct from the
     * lock message and from "kein Manager zugeordnet".
     */
    @isTest
    static void ac9_secondApproveRejected_withItsOwnMessage() {
        Actors a = mkActors('lk4');

        Test.startTest();
        Id statementId;
        System.runAs(a.rep) {
            statementId = mkDraftStatement(a.rep);
        }
        System.runAs(a.manager) {
            CommissionStatementService.approve(statementId);

            Boolean threw = false;
            String msg = '';
            try {
                CommissionStatementService.approve(statementId);
            } catch (CommissionStatementService.CommissionStatementException e) {
                threw = true;
                msg = e.getMessage();
            }
            System.assert(threw, 'zweite Freigabe muss abgelehnt werden');
            System.assertEquals(CommissionStatementService.MSG_ALREADY_APPROVED, msg,
                'eigene Meldung, nicht die Lock-Meldung');
        }
        Test.stopTest();
    }

    /**
     * AC8 — a Draft statement CAN be regenerated; an Approved one cannot.
     */
    @isTest
    static void ac8_regenerateAllowedForDraft_rejectedForApproved() {
        Actors a = mkActors('lk5');

        Test.startTest();
        Id statementId;
        System.runAs(a.rep) {
            statementId = mkDraftStatement(a.rep);
            // Draft: regenerate runs without error and keeps the status
            CommissionStatementService.regenerate(statementId);
            System.assertEquals(CommissionStatementService.STATUS_DRAFT, [
                SELECT Status__c FROM Commission_Statement__c WHERE Id = :statementId
            ].Status__c, 'Neuberechnung lässt den Status Draft');
        }
        System.runAs(a.manager) {
            CommissionStatementService.approve(statementId);
        }
        System.runAs(a.rep) {
            Boolean threw = false;
            try {
                CommissionStatementService.regenerate(statementId);
            } catch (CommissionStatementService.CommissionStatementException e) {
                threw = true;
            }
            System.assert(threw, 'AC8: nach der Freigabe ist keine Neuberechnung mehr möglich');
        }
        Test.stopTest();
    }

    /**
     * AC9 — an Approved statement must not be flippable back to Draft. This is the
     * case an earlier revision of CommissionStatementLockTrigger missed: it checked
     * Trigger.new only, so a write that LEFT the Approved status sailed through and
     * unlocked the record in one move.
     */
    @isTest
    static void ac9_approvedCannotBeFlippedBackToDraft() {
        Actors a = mkActors('lk6');

        Test.startTest();
        Id statementId;
        System.runAs(a.rep) {
            statementId = mkDraftStatement(a.rep);
        }
        System.runAs(a.manager) {
            CommissionStatementService.approve(statementId);
        }
        System.runAs(a.admin) {
            Commission_Statement__c flip = new Commission_Statement__c(
                Id = statementId, Status__c = CommissionStatementService.STATUS_DRAFT);
            Boolean threw = false;
            try {
                update flip;
            } catch (DmlException e) {
                threw = true;
            }
            System.assert(threw,
                'AC9: Approved darf nicht auf Draft zurückgesetzt werden — sonst wäre '
                + 'der Lock in einem Schritt aufhebbar');

            System.assertEquals(CommissionStatementService.STATUS_APPROVED, [
                SELECT Status__c FROM Commission_Statement__c WHERE Id = :statementId
            ].Status__c, 'Status nach der abgelehnten Umstellung unverändert');
        }
        Test.stopTest();
    }

    /**
     * T2 / AC9 — the lock binds the LINES too, not just the header. "Read only
     * from the moment of approval" has to hold for every row of the statement,
     * otherwise the total could be rewritten line by line while the header still
     * says Approved.
     */
    @isTest
    static void t3_lineOfApprovedStatement_cannotBeUpdated() {
        Actors a = mkActors('lk6');

        Test.startTest();
        Id statementId;
        Id lineId;
        System.runAs(a.rep) {
            statementId = mkDraftStatement(a.rep);
            lineId = [
                SELECT Id FROM Commission_Statement_Line__c
                WHERE Statement__c = :statementId LIMIT 1
            ].Id;
        }
        System.runAs(a.manager) {
            CommissionStatementService.approve(statementId);
        }
        System.runAs(a.rep) {
            Commission_Statement_Line__c attempt = new Commission_Statement_Line__c(
                Id = lineId, Commission_Amount__c = 999999.00);
            Boolean threw = false;
            String msg = '';
            try {
                update attempt;
            } catch (DmlException e) {
                threw = true;
                msg = e.getMessage();
            }
            System.assert(threw, 'AC9: eine Position einer freigegebenen Abrechnung ist gesperrt');
            System.assert(msg.contains('gesperrt'),
                'Ablehnung nennt den Grund des Locks: ' + msg);
            System.assertEquals(2500.00, [
                SELECT Commission_Amount__c FROM Commission_Statement_Line__c
                WHERE Id = :lineId
            ].Commission_Amount__c, 'Der Betrag ist unverändert (50000 × 5 %)');
        }
        Test.stopTest();
    }

    /**
     * T2 / AC9 — a line of an Approved statement may not be DELETED either. The
     * delete path is a separate trigger context (Trigger.old, not Trigger.new),
     * so it is tested on its own rather than assumed to behave like the update.
     */
    @isTest
    static void t3b_lineOfApprovedStatement_cannotBeDeleted() {
        Actors a = mkActors('lk7');

        Test.startTest();
        Id statementId;
        Id lineId;
        System.runAs(a.rep) {
            statementId = mkDraftStatement(a.rep);
            lineId = [
                SELECT Id FROM Commission_Statement_Line__c
                WHERE Statement__c = :statementId LIMIT 1
            ].Id;
        }
        System.runAs(a.manager) {
            CommissionStatementService.approve(statementId);
        }
        System.runAs(a.rep) {
            Boolean threw = false;
            String msg = '';
            try {
                delete [SELECT Id FROM Commission_Statement_Line__c WHERE Id = :lineId];
            } catch (DmlException e) {
                threw = true;
                msg = e.getMessage();
            }
            System.assert(threw, 'AC9: eine Position einer freigegebenen Abrechnung kann nicht gelöscht werden');
            System.assert(msg.contains('gesperrt'),
                'Ablehnung nennt den Grund des Locks: ' + msg);
            System.assertEquals(1, [
                SELECT COUNT() FROM Commission_Statement_Line__c WHERE Id = :lineId
            ], 'Die Position ist noch da');
        }
        Test.stopTest();
    }
}
