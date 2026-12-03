// Measures the DEPLOYED cleanup engine in an execution context (the live Account
// census is visible here; inside an @isTest run `from Account` reads 0 rows).
Map<String, Object> page = AccountDuplicateController.cleanupList();
Map<String, Object> stats = new Map<String, Object>();
for (String k : new List<String>{ 'rows', 'fixtureRows', 'truncated', 'limit', 'maxBucket', 'scanned', 'soql', 'cpuMs', 'families' }) {
    if (page.containsKey(k)) { stats.put(k, page.get(k)); }
}
System.debug('SCRUM497 cleanupList stats: ' + JSON.serialize(stats));
List<Map<String, Object>> rows = (List<Map<String, Object>>) page.get('rows');
Map<String, Integer> byReason = new Map<String, Integer>();
Integer i = 0;
for (Map<String, Object> r : rows) {
    String reason = (String) r.get('reason');
    byReason.put(reason, (byReason.containsKey(reason) ? byReason.get(reason) : 0) + 1);
    if (i < 12) {
        System.debug('SCRUM497 row ' + i + ': ' + (String) r.get('aName') + ' <-> ' + (String) r.get('bName')
            + ' reason=' + reason + ' link=' + (String) r.get('link')
            + ' edit=' + JSON.serialize(r.get('editDistance')));
    }
    i++;
}
System.debug('SCRUM497 rowsByReason: ' + JSON.serialize(byReason));
