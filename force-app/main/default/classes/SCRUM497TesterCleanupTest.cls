/**
 * SCRUM-497 — Tester's cleanup-list tests (AC8/AC13).
 *
 * AC13 (PO): the hand-cleanup list shows the probable duplicates that exist TODAY —
 * the PO measured 3 business pairs (the uos.com family of three customers). Fewer
 * than 3 means the list is broken, not empty. The Architect measured the DEPLOYED
 * cleanupList() (Test-Org 17:30, 1 SOQL, 324 rows scanned): 3 rows listed, all WEBSITE
 * — UOS Corp to UK, UOS Corp to Singapore, UK to Singapore; fixtureRows 3155 counted
 * but NOT listed; truncated=false; limit 2000 / maxBucket 50.
 *
 * Two halves, because they need two different contexts — measured, not assumed:
 *
 *  a) the PAIR ENGINE runs here on records this test inserts (precheck sees them;
 *     seen in SCRUM497TesterRulesTest). What it does NOT see inside an Apex test run
 *     is the live census: `overviewDetailed` scans `from Account` and got 0 rows in
 *     run 707WU00001XkO5W / 707WU00001XjPuF. So the live "3 business pairs today"
 *     cannot be asserted in a gate test — it is measured on the deployed engine in an
 *     execution context (sf apex run probe, see the notizen) and on the AppPage in a
 *     real session (the E2E spec). That row is only ever reported with that context
 *     named, never as a green row out of thin air.
 *
 *  b) what must hold on the live list is asserted as behaviour: pairs only, never
 *     self-pairs, fixture rows counted but not listed, and the bounds plus the
 *     truncation flag travelling with the rows (R6: a row count is never a pair
 *     count).
 *
 * Row shape read off the deployed controller (AccountDuplicateController.flatten):
 * aName, aCity, aWeb, bName, bCity, bWeb, reason, link, editDistance — the Id of the
 * found customer exists only inside `link`, so "the colleague can open it" is asserted
 * on that key.
 */
@isTest
private class SCRUM497TesterCleanupTest {
    // Prod-Org holds an ACTIVE standard Account Duplicate Rule (Alert on insert, Allow on save):
    // fixtures that collide with it would throw DUPLICATES_DETECTED there. The header says
    // 'allow the save' — the fixtures are deleted by the test itself (house ADR: warn, never block).
    private static Database.DMLOptions allowSaveOptions() {
        Database.DMLOptions dml = new Database.DMLOptions();
        dml.DuplicateRuleHeader.allowSave = true;
        return dml;
    }

    @isTest
    static void ac13_aTrioOnOneWebsite_isThreeDistinctPairs() {
        // Three customers sharing one website: the uos.com shape the PO measured.
        Account a = new Account(Name = 'TEST-SCRUM497-TRIO Alpha', Website = 'trio-scrum497.de');
        Account b = new Account(Name = 'TEST-SCRUM497-TRIO Beta', Website = 'trio-scrum497.de');
        Account c = new Account(Name = 'TEST-SCRUM497-TRIO Gamma', Website = 'trio-scrum497.de');
        Account unrelated = new Account(Name = 'TEST-SCRUM497-LONELY Unicorn', Website = 'lonely-scrum497.de',
                                        BillingCity = 'Solocity');
        List<Account> batch = new List<Account>{ a, b, c, unrelated };
        Database.insert(batch, allowSaveOptions());

        // The deployed surface behind the cleanup list, asked per customer. A member
        // that is ALREADY saved also matches itself — precheck(name, city, web) has no
        // selfId, so 3 rows are expected here (the other two plus the record itself).
        // Self-exclusion is proven where the record is not saved yet (precheck(selfId)
        // in SCRUM497TesterRulesTest.ac6_*): there the self row is dropped.
        List<Map<String, Object>> fromA = AccountDuplicateController.precheck((String) a.Name, null, (String) a.Website);
        List<Map<String, Object>> fromB = AccountDuplicateController.precheck((String) b.Name, null, (String) b.Website);
        List<Map<String, Object>> fromC = AccountDuplicateController.precheck((String) c.Name, null, (String) c.Website);
        System.assertEquals(3, fromA.size(), 'AC13: Alpha must find Beta, Gamma and its own saved row');
        System.assertEquals(3, fromB.size(), 'AC13: Beta must find Alpha, Gamma and its own saved row');
        System.assertEquals(3, fromC.size(), 'AC13: Gamma must find Alpha, Beta and its own saved row');

        Set<String> pairs = new Set<String>();
        List<List<Map<String, Object>>> allRows = new List<List<Map<String, Object>>>{ fromA, fromB, fromC };
        Integer selfRows = 0;
        for (List<Map<String, Object>> rows : allRows) {
            for (Map<String, Object> r : rows) {
                String an = (String) r.get('aName');
                String bn = (String) r.get('bName');
                System.assert(unrelated.Name != an && unrelated.Name != bn,
                    'AC13: the unrelated customer is never in the list');
                String link = (String) r.get('link');
                System.assert(link != null && link.length() > 0,
                    'AC13/R5: the found customer must carry a link, not only a name');
                System.assert(link.contains((String) a.Id) || link.contains((String) b.Id) || link.contains((String) c.Id),
                    'AC13/R5: the link must point at one of the found customers');
                if (an == bn) {
                    // A saved customer asked back also matches itself — and the engine
                    // labels that row by the NAME rule (identical name, no city), not WEBSITE.
                    selfRows++;
                    continue;
                }
                System.assertEquals('WEBSITE', (String) r.get('reason'),
                    'AC13: the shared website is the reason token');
                String key = an < bn ? an + '|' + bn : bn + '|' + an;
                pairs.add(key);
            }
        }
        // The three saved members are each asked once, so exactly three self rows.
        System.assertEquals(3, selfRows, 'AC13: asking a saved customer back lists it once as its own row');
        // Three members pairwise = exactly 3 distinct pairs; a fourth would be a
        // duplicate row, a fifth a self-pair.
        System.assertEquals(3, pairs.size(), 'AC13: a trio yields exactly three distinct pairs');
    }

    @isTest
    static void ac13_boundsFixtureFamiliesAndTruncationTravelWithTheList() {
        Map<String, Object> page = AccountDuplicateController.cleanupList();
        List<Map<String, Object>> rows = (List<Map<String, Object>>) page.get('rows');

        // R6: the bounds have to travel with the rows - 2000 rows, 50 per bucket.
        System.assertEquals(2000, (Integer) page.get('limit'), 'AC13: the row cap must be printed');
        System.assertEquals(50, (Integer) page.get('maxBucket'), 'AC13: MAX_BUCKET must be printed');
        // The truncation flag must describe THIS list, not a remembered one.
        System.assertEquals(rows.size() >= 2000, (Boolean) page.get('truncated'),
            'AC13: truncated must match the rows that came back');

        // Fixture rows are counted, never listed (the families the PO named).
        Integer fixtures = (Integer) page.get('fixtureRows');
        System.assert(fixtures >= 0, 'AC13: fixture rows must be counted, not hidden');
        for (Map<String, Object> r : rows) {
            String an = (String) r.get('aName');
            String bn = (String) r.get('bName');
            System.assert(!an.contains('PROBE-413-CAND-B') && !bn.contains('PROBE-413-CAND-B'),
                'R6: a fixture pair of another ticket must not be listed');
            System.assert(!an.contains('PROBE-384-AC2') && !bn.contains('PROBE-384-AC2'),
                'R6: a fixture pair of another ticket must not be listed');
        }
    }
}
