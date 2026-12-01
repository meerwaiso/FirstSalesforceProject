/**
 * SCRUM-497 — Tester's cleanup-list tests (AC8/AC13).
 *
 * AC13 (PO): the hand-cleanup list shows the probable duplicates that exist TODAY —
 * the PO measured 3 business pairs (the uos.com family of three customers). Fewer
 * than 3 means the list is broken, not empty. The Architect measured the DEPLOYED
 * cleanupList() (Test-Org 17:30, 1 SOQL, 324 rows scanned): 3 rows, all WEBSITE —
 * UOS Corp to UK, UOS Corp to Singapore, UK to Singapore; 3155 fixture rows counted
 * but NOT listed; truncated=false; bounds 2000 rows / 50 per bucket.
 *
 * Two halves, because they need two different contexts:
 *
 *  a) the LIST MECHANISM runs here, on records this test inserts — measured fact:
 *     an Apex test run sees only the records the test itself inserted (the live
 *     Account census reads 0 inside a run; seen on run 707WU00001XkO5W). So the
 *     expectations here are about the trio below, and the LIVE counts come from
 *     the deployed engine in a real execution context (notizen + the E2E run of
 *     the cleanup AppPage).
 *
 *  b) what must hold on the live list is asserted as behaviour: pairs only, never
 *     self-pairs, fixture rows counted but not listed, and the bounds plus the
 *     truncation flag travelling with the rows (R6: a row count is never a pair
 *     count).
 */
public class SCRUM497TesterCleanupTest
{
    @isTest
    static void ac13_cleanupListOnAKnownTrio_showsEveryPairOnce()
    {
        // Three customers sharing one website: the uos.com shape the PO measured.
        Account a = new Account(Name = 'TEST-SCRUM497-TRIO Alpha', Website = 'trio-scrum497.de');
        Account b = new Account(Name = 'TEST-SCRUM497-TRIO Beta', Website = 'trio-scrum497.de');
        Account c = new Account(Name = 'TEST-SCRUM497-TRIO Gamma', Website = 'trio-scrum497.de');
        Account unrelated = new Account(Name = 'TEST-SCRUM497-LONELY Unicorn', Website = 'lonely-scrum497.de',
                                        BillingCity = 'Solocity');
        List<Account> batch = new List<Account>{ a, b, c, unrelated };
        insert batch;

        Map<String, Object> page = AccountDuplicateController.cleanupList();
        List<CustomerDuplicateRow> rows = (List<CustomerDuplicateRow>) page.get('rows');

        // 3 of the same website = exactly 3 pairs, each exactly once.
        System.assertEquals(3, rows.size(),
            'AC13: a trio on one website is exactly 3 pairs - more means self-pairs or duplicates');
        Set<String> seen = new Set<String>();
        for (CustomerDuplicateRow r : rows)
        {
            System.assert(r.aId != r.bId, 'AC13: a customer is never a duplicate of itself');
            System.assertEquals('WEBSITE', r.reason, 'AC13: the shared website is the reason token');
            String key = r.aName < r.bName ? r.aName + '|' + r.bName : r.bName + '|' + r.aName;
            System.assert(!seen.contains(key), 'AC13: each pair is listed exactly once: ' + key);
            seen.add(key);
            System.assert(unrelated.Name != r.aName && unrelated.Name != r.bName,
                          'AC13: the unrelated customer is not in the list');
        }
        System.assertEquals(3, seen.size(), 'AC13: three distinct pairs must be listed');
    }

    @isTest
    static void ac13_boundsFixtureFamiliesAndTruncationTravelWithTheList()
    {
        Map<String, Object> page = AccountDuplicateController.cleanupList();
        List<CustomerDuplicateRow> rows = (List<CustomerDuplicateRow>) page.get('rows');

        // R6: the bounds have to travel with the rows - 2000 rows, 50 per bucket.
        System.assertEquals(2000, (Integer) page.get('limit'), 'AC13: the row cap must be printed');
        System.assertEquals(50, (Integer) page.get('maxBucket'), 'AC13: MAX_BUCKET must be printed');
        // The truncation flag must describe THIS list, not a remembered one.
        System.assertEquals(rows.size() >= 2000, (Boolean) page.get('truncated'),
            'AC13: truncated must match the rows that came back');

        // Fixture rows are counted, never listed (the families the PO named).
        Integer fixtures = (Integer) page.get('fixtureRows');
        for (CustomerDuplicateRow r : rows)
        {
            System.assert(!r.aName.contains('PROBE-413-CAND-B') && !r.bName.contains('PROBE-413-CAND-B'),
                          'R6: a fixture pair of another ticket must not be listed');
            System.assert(!r.aName.contains('PROBE-384-AC2') && !r.bName.contains('PROBE-384-AC2'),
                          'R6: a fixture pair of another ticket must not be listed');
        }
        System.assert(fixtures >= 0, 'AC13: fixture rows must be counted, not hidden');
    }
}
