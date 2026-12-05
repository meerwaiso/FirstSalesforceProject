/**
 * [SCRUM-507] SCRUM507CommissionEventTest — covers the two pieces the
 * AC1–AC12 classes do not exercise:
 *
 *  - OpportunityCommissionHandler (ADR-6): the Commission_Event__c rows that a
 *    stage change away from Closed Won or a dropped Amount must produce. These
 *    events are what make the 90-day clawback window (AC7) checkable at all.
 *  - CommissionConfigKeyHandler: the duplicate tokens of the two config objects.
 *
 * Both are driven through their public entry points instead of through real
 * Opportunity dml: the org carries house validation rules and triggers on
 * Opportunity that have nothing to do with this ticket, and a test that trips
 * over them would measure the wrong thing.
 *
 * SETUP DML (User + PermissionSetAssignment) runs first and strictly outside
 * runAs — a user cannot grant himself a permission set — and every business
 * DML then runs inside a single System.runAs.
 *
 * @author developer-agent
 * @date 2026-12-05
 */
@isTest
private class SCRUM507CommissionEventTest {

    private static final Date CLOSE = Date.newInstance(2026, 1, 15);

    private class Fixture {
        Opportunity deal;
        User rep;
    }

    /** A won deal with one 100 % rep split. */
    private static Fixture mkWonDeal(String tag) {
        Fixture f = new Fixture();
        // SETUP DML first, outside runAs
        f.rep = SCRUM507CommissionFixtures.mkEngineUser(tag);
        System.runAs(f.rep) {
            f.deal = SCRUM507CommissionFixtures.mkDeal(
                'SCRUM-507 EVENT deal ' + tag, 10000.00, CLOSE, true, null);
            SCRUM507CommissionFixtures.mkSplit(f.deal.Id, f.rep.Id, 100.00);
        }
        return f;
    }

    private static void handle(Opportunity before, Opportunity after) {
        OpportunityCommissionHandler.handleWonDeals(
            new List<Opportunity>{ after },
            new Map<Id, Opportunity>{ before.Id => before });
    }

    /**
     * A deal that leaves Closed Won is CANCELLED: the clawback must carry the
     * full previous amount, because the whole commission was earned on it.
     */
    @isTest
    static void stageLeavesClosedWon_writesCancelledEvent() {
        Fixture f = mkWonDeal('ev1');
        Opportunity before = new Opportunity(
            Id = f.deal.Id, StageName = 'Closed Won', Amount = 10000.00);
        Opportunity after = new Opportunity(
            Id = f.deal.Id, StageName = 'Closed Lost', Amount = 10000.00);

        Test.startTest();
        System.runAs(f.rep) {
            handle(before, after);
        }
        Test.stopTest();

        List<Commission_Event__c> events = [
            SELECT Event_Type__c, Previous_Amount__c, New_Amount__c
            FROM Commission_Event__c WHERE Deal__c = :f.deal.Id
        ];
        System.assertEquals(1, events.size(), 'Genau ein Event pro betroffener split-Zeile');
        System.assertEquals('Cancelled', events[0].Event_Type__c);
        System.assertEquals(10000.00, events[0].Previous_Amount__c);
        System.assertEquals(0.00, events[0].New_Amount__c,
            'A cancelled deal claws back the FULL amount');
    }

    /**
     * A still-won deal whose Amount went down is REDUCED: only the difference is
     * clawed back, so both amounts must be carried on the row (AC7).
     */
    @isTest
    static void amountDroppedOnAWonDeal_writesReducedEvent() {
        Fixture f = mkWonDeal('ev2');
        Opportunity before = new Opportunity(
            Id = f.deal.Id, StageName = 'Closed Won', Amount = 10000.00);
        Opportunity after = new Opportunity(
            Id = f.deal.Id, StageName = 'Closed Won', Amount = 4000.00);

        Test.startTest();
        System.runAs(f.rep) {
            handle(before, after);
        }
        Test.stopTest();

        List<Commission_Event__c> events = [
            SELECT Event_Type__c, Previous_Amount__c, New_Amount__c
            FROM Commission_Event__c WHERE Deal__c = :f.deal.Id
        ];
        System.assertEquals(1, events.size(), 'Genau ein Event');
        System.assertEquals('Reduced', events[0].Event_Type__c);
        System.assertEquals(10000.00, events[0].Previous_Amount__c);
        System.assertEquals(4000.00, events[0].New_Amount__c,
            'The reduced amount is carried so the engine can compute the difference');
    }

    /**
     * The negative case: an update that neither changes the won state nor drops
     * the Amount must NOT write an event, otherwise every edit would book a
     * clawback.
     */
    @isTest
    static void unrelatedUpdate_writesNoEvent() {
        Fixture f = mkWonDeal('ev3');
        Opportunity before = new Opportunity(
            Id = f.deal.Id, StageName = 'Closed Won', Amount = 10000.00);
        Opportunity after = new Opportunity(
            Id = f.deal.Id, StageName = 'Closed Won', Amount = 10000.00);
        after.Name = 'Nur der Name hat sich geaendert';

        Test.startTest();
        System.runAs(f.rep) {
            handle(before, after);
        }
        Test.stopTest();

        System.assertEquals(0, [
            SELECT COUNT() FROM Commission_Event__c WHERE Deal__c = :f.deal.Id
        ], 'Eine gleichwertige Abrechnung darf keinen Clawback ausloesen');
    }

    /**
     * A deal that was NEVER won cannot be cancelled — moving a Prospect to
     * Closed Lost is not a commission event.
     */
    @isTest
    static void dealThatWasNeverWon_writesNoEvent() {
        Fixture f = mkWonDeal('ev4');
        Opportunity before = new Opportunity(
            Id = f.deal.Id, StageName = 'Prospecting', Amount = 10000.00);
        Opportunity after = new Opportunity(
            Id = f.deal.Id, StageName = 'Closed Lost', Amount = 10000.00);

        Test.startTest();
        System.runAs(f.rep) {
            handle(before, after);
        }
        Test.stopTest();

        System.assertEquals(0, [
            SELECT COUNT() FROM Commission_Event__c WHERE Deal__c = :f.deal.Id
        ], 'Ein Deal, der nie gewonnen war, hat keine Provision gegenzubuchen');
    }

    /**
     * CommissionConfigKeyHandler — the duplicate tokens. A row without a Rep is
     * left alone on purpose (Rep__c cannot be required at metadata level, so an
     * incomplete row must not produce a token that collides with every other
     * incomplete row), and a blank product family falls back to 'Standard'.
     */
    @isTest
    static void configKeys_skipRowsWithoutRepAndFallBackToStandardFamily() {
        Rep_Quarterly_Target__c noRep = new Rep_Quarterly_Target__c();
        Rep_Quarterly_Target__c withRep = new Rep_Quarterly_Target__c(
            Rep__c = UserInfo.getUserId(),
            Quarter_Year__c = Decimal.valueOf(2026),
            Quarter_Number__c = Decimal.valueOf(1));

        CommissionConfigKeyHandler.fillTargetKeys(
            new List<Rep_Quarterly_Target__c>{ noRep, withRep });

        System.assertEquals(null, noRep.Unique_Key__c,
            'Ohne Rep bleibt der Token leer — sonst kollidierte jede unvollstaendige Zeile');
        System.assert(withRep.Unique_Key__c.contains('-2026-Q1'),
            'Der Token traegt Jahr und Quartal: ' + withRep.Unique_Key__c);
        System.assert(!withRep.Unique_Key__c.contains('2026.00'),
            'Das Jahr muss als 2026 und nicht als 2026.00 im Token stehen');

        Commission_Rate__c blankFamily = new Commission_Rate__c(
            Rep__c = UserInfo.getUserId(),
            Quarter_Year__c = Decimal.valueOf(2026),
            Quarter_Number__c = Decimal.valueOf(2),
            Product_Family__c = '   ');

        CommissionConfigKeyHandler.fillRateKeys(
            new List<Commission_Rate__c>{ blankFamily });

        System.assert(blankFamily.Unique_Key__c.endsWith('-Standard'),
            'Eine leere Produktfamilie faellt auf Standard zurueck: '
            + blankFamily.Unique_Key__c);

        // null and empty input must be a no-op rather than an exception
        CommissionConfigKeyHandler.fillTargetKeys(null);
        CommissionConfigKeyHandler.fillRateKeys(new List<Commission_Rate__c>());
    }
}
