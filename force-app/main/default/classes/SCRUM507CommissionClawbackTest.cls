/**
 * [SCRUM-507] AC7 / T4 — clawbacks and the 90-day window.
 *
 * THE WINDOW, AND WHY THE TESTS USE Test.setCreatedDate:
 * the engine selects events by their CreatedDate falling inside the calculated
 * month and then measures `eventDate - deal.CloseDate`. In a test CreatedDate is
 * "now", which would drift with the calendar and make T4 non-deterministic. So
 * the tests pin both dates: CloseDate 2026-01-15, event on 2026-04-14 (day 89)
 * or 2026-04-16 (day 91), and calculate April.
 *
 * That also exercises the cross-quarter case on purpose: the deal sits in Q1,
 * the event in Q2. CommissionStatementService loads the clawback originals
 * separately for exactly this reason.
 *
 * THE ORIGINAL MONTH MUST BE APPROVED (OP3): an unapproved original is
 * recalculated instead, so a negative line would be wrong. Every test here
 * therefore approves the January statement first — which is why a manager user
 * is part of the fixture.
 *
 * HOUSE RULE (442/467): User / PermissionSetAssignment DML strictly first, all
 * business DML afterwards under System.runAs.
 *
 * @author developer-agent
 * @date 2026-12-5
 */
@isTest
private class SCRUM507CommissionClawbackTest {

    private static final Date CLOSE = Date.newInstance(2026, 1, 15);
    private static final Date JAN = Date.newInstance(2026, 1, 1);
    private static final Date APR = Date.newInstance(2026, 4, 1);

    private class Actors {
        User rep;
        User manager;
    }

    /** SETUP DML — runs before any business DML. */
    private static Actors mkActors(String tag) {
        Actors a = new Actors();
        a.manager = SCRUM507CommissionFixtures.mkUser(
            tag + 'm', new List<String>{ 'SCRUM507_CommissionManager' });
        List<String> repPs = new List<String>{ 'SCRUM507_CommissionAdmin' };
        repPs.addAll(SCRUM507CommissionFixtures.foreignPs());
        a.rep = SCRUM507CommissionFixtures.mkUser(tag + 'r', repPs, a.manager.Id);
        return a;
    }

    /** Builds the won deal, its target/rates and the January statement. */
    private static Opportunity mkSetup(User rep) {
        SCRUM507CommissionFixtures.mkTarget(rep.Id, 2026, 1, 100000.00);
        SCRUM507CommissionFixtures.mkRate(rep.Id, 2026, 1,
                                          CommissionStatementService.STANDARD_FAMILY,
                                          5.00, 8.00);
        Opportunity deal = SCRUM507CommissionFixtures.mkDeal(
            'SCRUM-507 CLAWBACK deal', 10000.00, CLOSE, true, null);
        SCRUM507CommissionFixtures.mkSplit(deal.Id, rep.Id, 100.00);
        return deal;
    }

    /** Writes the January statement and hands back its id. */
    private static Id mkJanuaryStatement(User rep) {
        List<Commission_Statement__c> written =
            CommissionStatementService.calculate(new Set<Id>{ rep.Id }, JAN);
        System.assertEquals(1, written.size(), 'Fixture: eine Januar-Abrechnung');
        return written[0].Id;
    }

    /**
     * T4 — an event on day 89 after CloseDate IS inside the window and produces
     * a negative Clawback line.
     */
    @isTest
    static void t4_eventOnDay89_producesNegativeClawbackLine() {
        Actors a = mkActors('cb1');

        // Test.setCreatedDate() is only legal BEFORE Test.startTest(), so the
        // fixture and the event date are set up outside the measured window and
        // only the calculate() call runs inside it.
        Id statementId;
        Opportunity deal;
        Commission_Event__c ev;
        System.runAs(a.rep) {
            deal = mkSetup(a.rep);
            statementId = mkJanuaryStatement(a.rep);
            // day 89: 2026-01-15 + 89 days = 2026-04-14
            ev = SCRUM507CommissionFixtures.mkEvent(
                deal.Id, a.rep.Id, 'Cancelled', 10000.00, 0.00);
        }
        System.runAs(a.manager) {
            CommissionStatementService.approve(statementId);
        }
        Test.setCreatedDate(ev.Id, Date.newInstance(2026, 4, 14));

        Test.startTest();
        System.runAs(a.rep) {
            List<Commission_Statement__c> april =
                CommissionStatementService.calculate(new Set<Id>{ a.rep.Id }, APR);
            System.assertEquals(1, april.size(), 'Eine April-Abrechnung');

            List<Commission_Statement_Line__c> lines =
                SCRUM507CommissionFixtures.linesOf(april[0].Id);
            System.assertEquals(1, lines.size(),
                'Tag 89 liegt IM Fenster — genau eine Clawback-Zeile');
            System.assertEquals('Clawback', lines[0].Line_Type__c);
            System.assertEquals(-500.00, lines[0].Commission_Amount__c,
                '10000 × 5 % = -500, vorzeichenbehaftet');
        }
        Test.stopTest();
    }

    /**
     * T4 — an event on day 91 after CloseDate is OUTSIDE the window and produces
     * no negative line at all.
     */
    @isTest
    static void t4_eventOnDay91_producesNoClawbackLine() {
        Actors a = mkActors('cb2');

        Id statementId;
        Opportunity deal;
        Commission_Event__c ev;
        System.runAs(a.rep) {
            deal = mkSetup(a.rep);
            statementId = mkJanuaryStatement(a.rep);
            // day 91: 2026-01-15 + 91 days = 2026-04-16
            ev = SCRUM507CommissionFixtures.mkEvent(
                deal.Id, a.rep.Id, 'Cancelled', 10000.00, 0.00);
        }
        System.runAs(a.manager) {
            CommissionStatementService.approve(statementId);
        }
        Test.setCreatedDate(ev.Id, Date.newInstance(2026, 4, 16));

        Test.startTest();
        System.runAs(a.rep) {
            List<Commission_Statement__c> april =
                CommissionStatementService.calculate(new Set<Id>{ a.rep.Id }, APR);
            System.assertEquals(1, april.size(), 'Eine April-Abrechnung');

            List<Commission_Statement_Line__c> lines =
                SCRUM507CommissionFixtures.linesOf(april[0].Id);
            System.assertEquals(0, lines.size(),
                'Tag 91 liegt AUSSERHALB des 90-Tage-Fensters — keine Zeile');
            System.assertEquals(0.00, april[0].Total_Commission__c,
                'Total bleibt 0,00');
        }
        Test.stopTest();
    }

    /**
     * AC7 — a REDUCED deal claws back only the DIFFERENCE, not the full amount.
     */
    @isTest
    static void ac7_reducedDealClawsBackOnlyTheDifference() {
        Actors a = mkActors('cb3');

        Id statementId;
        Opportunity deal;
        System.runAs(a.rep) {
            deal = mkSetup(a.rep);
            statementId = mkJanuaryStatement(a.rep);
        }
        Commission_Event__c ev;
        System.runAs(a.rep) {
            // previous 10000, current 4000 → struck = 10000 - 4000 = 6000 at 5 % = -300.
            // Argument order is (previous, next) — the reverse would make `struck`
            // negative and the engine would silently skip the event.
            ev = SCRUM507CommissionFixtures.mkEvent(
                deal.Id, a.rep.Id, 'Reduced', 10000.00, 4000.00);
        }
        System.runAs(a.manager) {
            CommissionStatementService.approve(statementId);
        }
        Test.setCreatedDate(ev.Id, Date.newInstance(2026, 4, 14));

        Test.startTest();
        System.runAs(a.rep) {
            List<Commission_Statement__c> april =
                CommissionStatementService.calculate(new Set<Id>{ a.rep.Id }, APR);
            List<Commission_Statement_Line__c> lines =
                SCRUM507CommissionFixtures.linesOf(april[0].Id);
            System.assertEquals(1, lines.size(), 'Genau eine Clawback-Zeile');
            System.assertEquals(-300.00, lines[0].Commission_Amount__c,
                'Nur die Differenz (6000 × 5 %) wird gegengeucht');
            System.assertEquals(-6000.00, lines[0].Share_Amount__c,
                'Die anteilige Sales-Summe ist die Differenz');
        }
        Test.stopTest();
    }

    /**
     * OP3 — an UNAPPROVED original month is recalculated, not clawed back, so no
     * negative line may appear.
     */
    @isTest
    static void op3_unapprovedOriginalMonth_producesNoClawbackLine() {
        Actors a = mkActors('cb4');

        // setCreatedDate is only legal BEFORE Test.startTest()
        Opportunity deal;
        Commission_Event__c ev;
        System.runAs(a.rep) {
            deal = mkSetup(a.rep);
            mkJanuaryStatement(a.rep);   // stays Draft — deliberately NOT approved
            ev = SCRUM507CommissionFixtures.mkEvent(
                deal.Id, a.rep.Id, 'Cancelled', 10000.00, 0.00);
        }
        Test.setCreatedDate(ev.Id, Date.newInstance(2026, 4, 14));

        Test.startTest();
        System.runAs(a.rep) {
            List<Commission_Statement__c> april =
                CommissionStatementService.calculate(new Set<Id>{ a.rep.Id }, APR);
            List<Commission_Statement_Line__c> lines =
                SCRUM507CommissionFixtures.linesOf(april[0].Id);
            System.assertEquals(0, lines.size(),
                'OP3: ein nicht freigegebener Originalmonat wird neu berechnet, '
                + 'nicht gegengeucht');
        }
        Test.stopTest();
    }
}