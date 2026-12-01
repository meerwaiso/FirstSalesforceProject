/**
 * [SCRUM-497] Tester test for the hand-cleanup list (AC8 / AC13).
 *
 * The expected number comes from the PO (ticket comment 24143): 3 business pairs
 * today, the uos.com family of three customers found by the website rule.
 * Fewer than 3 means the list is broken, not empty. Fixture families are counted
 * but must not be listed, and the bounds (2000 rows / 50 per bucket) plus the
 * truncation flag must travel with the rows — a row count is never a pair count.
 */
@isTest
private class SCRUM497TesterCleanupTest {

    @isTest
    static void ac13_cleanupListShowsTheThreeBusinessPairs() {
        Map<String, Object> page = AccountDuplicateController.cleanupList();
        List<Map<String, Object>> rows = (List<Map<String, Object>>) page.get('rows');
        System.assertEquals(3, rows.size(),
            'AC13: the PO measured 3 business pairs today; fewer means the list is broken');

        Integer websiteRows = 0;
        for (Map<String, Object> r : rows) {
            String reason = (String) r.get('reason');
            if ('WEBSITE'.equals(reason)) {
                websiteRows = websiteRows + 1;
            }
            String aName = (String) r.get('aName');
            String bName = (String) r.get('bName');
            System.assert(aName.indexOf('United Oil') >= 0 && bName.indexOf('United Oil') >= 0,
                'AC13: a listed business pair must be the uos.com family the PO measured, got '
                + aName + ' / ' + bName);
            String link = (String) r.get('link');
            System.assert(link != null && link.length() > 0,
                'PO/AC: a found customer must be openable by the colleague, row: ' + aName + ' / ' + bName);
        }
        System.assertEquals(3, websiteRows,
            'AC13: all listed rows come from the website rule — the name rules find 0 pairs on live business data');
    }

    @isTest
    static void ac13_boundsFixtureFamiliesAndTruncationTravelWithTheList() {
        Map<String, Object> page = AccountDuplicateController.cleanupList();
        System.assertEquals(2000, (Integer) page.get('limit'), 'R6: the row cap must be printed');
        System.assertEquals(50, (Integer) page.get('maxBucket'), 'R6: the per-bucket cap must be printed');
        System.assertEquals(false, (Boolean) page.get('truncated'),
            'R6: on this data the list must not be silently truncated');
        Integer scanned = (Integer) page.get('scanned');
        System.assert(scanned > 300, 'AC13: the whole customer census is scanned, got ' + scanned);
        Integer fixtureRows = (Integer) page.get('fixtureRows');
        System.assert(fixtureRows > 0,
            'fixture pairs from other tickets exist and must be counted, not listed');
        String families = (String) page.get('fixtureFamilies');
        System.assert(families.indexOf('test') >= 0 && families.indexOf('probe') >= 0,
            'R6: every excluded fixture family must be named, got ' + families);
    }
}
