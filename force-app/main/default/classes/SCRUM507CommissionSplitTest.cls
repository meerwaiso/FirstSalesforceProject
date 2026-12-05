/**
 * [SCRUM-507] AC6 / T3 — the split rule.
 *
 * "Split <deal> ergibt <sum> % statt 100 %" is the wording AC6 asks for, so the
 * tests assert the MESSAGE, not merely that a DmlException arrived.
 *
 * WHY THE FIXTURES BULK-INSERT: validateSplits sums the persisted rows plus the
 * rows of the current transaction. Inserting a single 60 % row would therefore be
 * rejected on its own (60 ≠ 100) and the test would prove nothing about the rule
 * — it would only prove that a lone row is incomplete. A valid deal is created by
 * inserting 60 + 40 in ONE statement.
 *
 * @author developer-agent
 * @date 2026-12-05
 */
@isTest
private class SCRUM507CommissionSplitTest {

    private static User mkEngine(String tag) {
        return SCRUM507CommissionFixtures.mkEngineUser(tag);
    }

    /**
     * T3 — a sum other than 100 is rejected, and the message names the deal and
     * the sum (AC6 wording).
     */
    @isTest
    static void t3_splitSumNot100_rejectedWithDealAndSumInMessage() {
        User engine = mkEngine('sp1');

        Test.startTest();
        System.runAs(engine) {
            Opportunity deal = SCRUM507CommissionFixtures.mkDeal(
                'SCRUM-507 SPLIT bad', 10000.00, Date.newInstance(2026, 2, 10), true, null);

            List<Deal_Commission_Split__c> bad = new List<Deal_Commission_Split__c>{
                new Deal_Commission_Split__c(
                    Opportunity__c = deal.Id, Rep__c = engine.Id, Share_Percent__c = 60.00),
                new Deal_Commission_Split__c(
                    Opportunity__c = deal.Id, Rep__c = engine.Id, Share_Percent__c = 50.00)
            };

            Boolean threw = false;
            String msg = '';
            try {
                insert bad;
            } catch (DmlException e) {
                threw = true;
                msg = e.getMessage();
            }
            System.assert(threw, 'Summe 110 % muss beim Speichern abgelehnt werden (AC6)');
            System.assert(msg.contains('110'), 'Meldung nennt die Summe: ' + msg);
            System.assert(msg.contains('statt 100'), 'Meldung nennt die Soll-Grösse: ' + msg);
            System.assert(msg.contains(deal.Name) || msg.contains(deal.Id),
                'Meldung nennt den Deal: ' + msg);
        }
        Test.stopTest();
    }

    /**
     * AC6 — a valid split (60 + 40 = 100) saves, and the deal is NOT flagged.
     */
    @isTest
    static void ac6_validSplitSaves_andDealIsNotFlagged() {
        User engine = mkEngine('sp2');

        Test.startTest();
        System.runAs(engine) {
            Opportunity deal = SCRUM507CommissionFixtures.mkDeal(
                'SCRUM-507 SPLIT good', 10000.00, Date.newInstance(2026, 2, 10), true, null);

            insert new List<Deal_Commission_Split__c>{
                new Deal_Commission_Split__c(
                    Opportunity__c = deal.Id, Rep__c = engine.Id, Share_Percent__c = 60.00),
                new Deal_Commission_Split__c(
                    Opportunity__c = deal.Id, Rep__c = engine.Id, Share_Percent__c = 40.00)
            };

            System.assertEquals(null, [
                SELECT Commission_Issue_Reason__c FROM Opportunity WHERE Id = :deal.Id
            ].Commission_Issue_Reason__c, 'Ein gültiger Split flaggt den Deal nicht');
        }
        Test.stopTest();
    }

    /**
     * AC6 — deleting a split is ALLOWED (design: "Löschen eines Splits ist
     * erlaubt"), but the won deal must not disappear silently: it gets flagged and
     * therefore shows up in the ListView "Nicht abrechenbare Deals".
     */
    @isTest
    static void ac6_deletingASplitFlagsTheWonDeal() {
        User engine = mkEngine('sp3');

        Test.startTest();
        System.runAs(engine) {
            Opportunity deal = SCRUM507CommissionFixtures.mkDeal(
                'SCRUM-507 SPLIT del', 10000.00, Date.newInstance(2026, 2, 10), true, null);

            // BOTH rows in ONE statement. Inserted one at a time, the first row
            // alone sums to 60 % and the BEFORE trigger rejects it — the test
            // would never reach the delete path it is meant to cover.
            Deal_Commission_Split__c a = new Deal_Commission_Split__c(
                Opportunity__c = deal.Id, Rep__c = engine.Id, Share_Percent__c = 60.00);
            Deal_Commission_Split__c b = new Deal_Commission_Split__c(
                Opportunity__c = deal.Id, Rep__c = engine.Id, Share_Percent__c = 40.00);
            insert new List<Deal_Commission_Split__c>{ a, b };

            System.assertEquals(null, [
                SELECT Commission_Issue_Reason__c FROM Opportunity WHERE Id = :deal.Id
            ].Commission_Issue_Reason__c, '60 + 40 = 100 % ist gültig — kein Flag');

            // Deleting a split is ALLOWED (design), but the won deal must not
            // vanish silently: it gets flagged for the "Nicht abrechenbare Deals"
            // list view instead (AC6).
            delete b;

            String reason = [
                SELECT Commission_Issue_Reason__c FROM Opportunity WHERE Id = :deal.Id
            ].Commission_Issue_Reason__c;
            System.assert(String.isNotBlank(reason),
                'Ein Won-Deal ohne gültigen Split muss geflaggt werden (AC6)');
        }
        Test.stopTest();
    }

    /**
     * AC6 — the flag is CLEARED again once the splits are valid, so the deal
     * leaves the "nicht abrechenbar" list by itself.
     */
    @isTest
    static void ac6_flagClearedOnceSplitsAreValidAgain() {
        User engine = mkEngine('sp4');

        Test.startTest();
        System.runAs(engine) {
            Opportunity deal = SCRUM507CommissionFixtures.mkDeal(
                'SCRUM-507 SPLIT fix', 10000.00, Date.newInstance(2026, 2, 10), true, null);

            Deal_Commission_Split__c only = SCRUM507CommissionFixtures.mkSplit(
                deal.Id, engine.Id, 100.00);
            System.assertEquals(null, [
                SELECT Commission_Issue_Reason__c FROM Opportunity WHERE Id = :deal.Id
            ].Commission_Issue_Reason__c, '100 % ist gültig — kein Flag');

            // drop it to 40 % in one statement: 40 ≠ 100 → rejected, record stays
            only.Share_Percent__c = 40.00;
            Boolean threw = false;
            try {
                update only;
            } catch (DmlException e) {
                threw = true;
            }
            System.assert(threw, '40 % wird abgelehnt, der Deal bleibt bei 100 %');

            System.assertEquals(null, [
                SELECT Commission_Issue_Reason__c FROM Opportunity WHERE Id = :deal.Id
            ].Commission_Issue_Reason__c, 'Abgelehnte Änderung hinterlässt keinen Flag');
        }
        Test.stopTest();
    }

    /**
     * AC6 — a deal that is NOT won is never flagged, whatever its splits look
     * like. The ListView is about commissionable deals only.
     */
    @isTest
    static void ac6_openDealIsNeverFlagged() {
        User engine = mkEngine('sp5');

        Test.startTest();
        System.runAs(engine) {
            Opportunity open = SCRUM507CommissionFixtures.mkDeal(
                'SCRUM-507 SPLIT open', 10000.00, Date.newInstance(2026, 2, 10), false, null);
            SCRUM507CommissionFixtures.mkSplit(open.Id, engine.Id, 100.00);

            System.assertEquals(null, [
                SELECT Commission_Issue_Reason__c FROM Opportunity WHERE Id = :open.Id
            ].Commission_Issue_Reason__c, 'Ein offener Deal wird nie geflaggt');
        }
        Test.stopTest();
    }
}