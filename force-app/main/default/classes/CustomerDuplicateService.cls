public without sharing class CustomerDuplicateService {

    // SCRUM-497 (ADR-1): ONE rule implementation for trigger, import and cleanup list.
    // API names read from the org (sf sobject describe -s Account): Name, BillingCity, Website.
    public static Integer MAX_EDIT_DISTANCE = 2;
    static Integer MAX_CANDIDATES = 2000;
    static Integer MAX_BUCKET = 50;

    // ---------------------------------------------------------------- normalisation

    public static String normName(String raw) {
        return normalize(raw, false);
    }

    public static String normCity(String raw) {
        return normalize(raw, false);
    }

    public static String normWeb(String raw) {
        if (raw == null) {
            return '';
        }
        String w = raw.toLowerCase();
        if (w.startsWith('http://')) {
            w = w.substring(7);
        } else if (w.startsWith('https://')) {
            w = w.substring(8);
        }
        if (w.startsWith('www.')) {
            w = w.substring(4);
        }
        while (w.endsWith('/')) {
            w = w.substring(0, w.length() - 1);
        }
        return normalize(w, true);
    }

    static String txt(Object v) {
        if (v == null) {
            return '';
        }
        return (String) v;
    }

    // Lowercase, umlaut fold (ä→ae ö→oe ü→ue ß→ss), keep [a-z0-9] (plus '.' for domains).
    static String normalize(String raw, Boolean keepDot) {
        if (raw == null) {
            return '';
        }
        String low = raw.toLowerCase();
        String out = '';
        for (Integer i = 0; i < low.length(); i++) {
            String c = low.substring(i, i + 1);
            if (c == 'ä') { out += 'ae'; }
            else if (c == 'ö') { out += 'oe'; }
            else if (c == 'ü') { out += 'ue'; }
            else if (c == 'ß') { out += 'ss'; }
            else if ((c >= 'a' && c <= 'z') || (c >= '0' && c <= '9')) { out += c; }
            else if (keepDot && c == '.') { out += '.'; }
        }
        return out;
    }

    // Levenshtein with early exit (ADR-11 governor plan).
    static Integer editDistance(String a, String b, Integer cap) {
        Integer la = a.length();
        Integer lb = b.length();
        if (Math.abs(la - lb) > cap) {
            return cap + 1;
        }
        List<Integer> prev = new List<Integer>();
        for (Integer j = 0; j <= lb; j++) {
            prev.add(j);
        }
        for (Integer i = 1; i <= la; i++) {
            List<Integer> cur = new List<Integer>();
            Integer rowMin = i;
            cur.add(rowMin);
            String ca = a.substring(i - 1, i);
            for (Integer j = 1; j <= lb; j++) {
                Integer cost = (ca == b.substring(j - 1, j)) ? 0 : 1;
                Integer v = prev[j] + 1;
                if (cur[j - 1] + 1 < v) { v = cur[j - 1] + 1; }
                if (prev[j - 1] + cost < v) { v = prev[j - 1] + cost; }
                cur.add(v);
                if (v < rowMin) { rowMin = v; }
            }
            if (rowMin > cap) {
                return cap + 1;
            }
            prev = cur;
        }
        return prev[lb];
    }

    public static Boolean similar(String na, String nb) {
        if (na == null || nb == null || na == '' || nb == '') {
            return false;
        }
        if (na == nb) {
            return true;
        }
        Integer shorter = (na.length() <= nb.length()) ? na.length() : nb.length();
        if (shorter < 4) {
            return false;
        }
        return editDistance(na, nb, MAX_EDIT_DISTANCE) <= MAX_EDIT_DISTANCE;
    }

    // Rule A: name similar AND same city, both cities non-blank (ADR-9).
    static Boolean nameRuleHit(Account a, Account b) {
        String cityA = normCity(txt(a.BillingCity));
        String cityB = normCity(txt(b.BillingCity));
        if (cityA == '' || cityB == '' || cityA != cityB) {
            return false;
        }
        return similar(normName(txt(a.Name)), normName(txt(b.Name)));
    }

    // Rule C (PO decision, ticket comment 24132): both cities blank AND names IDENTICAL
    // after normalisation - no edit-distance slack, so the blank-city case stops being inert
    // (measured: 313 of 324 customers carry no BillingCity, so Rule A fires 0 times on live data).
    static Boolean noCityNameRuleHit(Account a, Account b) {
        String cityA = normCity(txt(a.BillingCity));
        String cityB = normCity(txt(b.BillingCity));
        if (cityA != '' || cityB != '') {
            return false;
        }
        String na = normName(txt(a.Name));
        String nb = normName(txt(b.Name));
        return na != '' && nb != '' && na == nb;
    }

    // Rule B: same website, both non-blank.
    static Boolean websiteRuleHit(Account a, Account b) {
        String wA = normWeb(txt(a.Website));
        String wB = normWeb(txt(b.Website));
        if (wA == '' || wB == '') {
            return false;
        }
        return wA == wB;
    }

    public static Boolean pairHit(Account a, Account b) {
        return nameRuleHit(a, b) || noCityNameRuleHit(a, b) || websiteRuleHit(a, b);
    }

    // Own token per rule so the Tester can count pairs per rule (AC8).
    static String hitReason(Account a, Account b) {
        if (nameRuleHit(a, b)) {
            return 'NAME_CITY';
        }
        if (noCityNameRuleHit(a, b)) {
            return 'NAME_NO_CITY';
        }
        return 'WEBSITE';
    }

    // ---------------------------------------------------------------- row shape

    static CustomerDuplicateRow rowOf(Account a, Account b, String reason) {
        CustomerDuplicateRow row = new CustomerDuplicateRow();
        row.aId = a.Id;
        row.aName = txt(a.Name);
        row.aCity = txt(a.BillingCity);
        row.aWeb = txt(a.Website);
        row.bId = b.Id;
        row.bName = txt(b.Name);
        row.bCity = txt(b.BillingCity);
        row.bWeb = txt(b.Website);
        row.reason = reason;
        return row;
    }

    // ---------------------------------------------------------------- candidates

    // At most two queries per invocation (ADR-11). Binds are List<String>, never a Set
    // (house pitfall: a bound Set from a test class compiles to a missing tmpVar slot).
    // Never throws: a reader without FLS loses that rule, the save is never blocked (ADR-4).
    public static List<Account> candidatesFor(List<Account> recs) {
        List<Account> out = new List<Account>();
        Set<Id> seen = new Set<Id>();
        Set<String> cityKeys = new Set<String>();
        Set<String> webKeys = new Set<String>();
        for (Account rec : recs) {
            String city = normCity(txt(rec.BillingCity));
            if (city != '') {
                cityKeys.add(txt(rec.BillingCity));
            }
            String web = normWeb(txt(rec.Website));
            if (web != '') {
                webKeys.add(txt(rec.Website));
            }
        }
        List<String> cityBind = new List<String>(cityKeys);
        List<String> webBind = new List<String>(webKeys);
        if (cityBind.size() > 0) {
            try {
                for (Account cand : [select Id, Name, BillingCity, Website from Account
                                     where BillingCity in :cityBind]) {
                    if (seen.add(cand.Id) && out.size() < MAX_CANDIDATES) {
                        out.add(cand);
                    }
                }
            } catch (Exception degrade) {
                System.debug('SCRUM-497 name rule unavailable for this reader: ' + degrade.getMessage());
            }
        }
        if (webBind.size() > 0) {
            try {
                for (Account cand : [select Id, Name, BillingCity, Website from Account
                                     where Website in :webBind]) {
                    if (seen.add(cand.Id) && out.size() < MAX_CANDIDATES) {
                        out.add(cand);
                    }
                }
            } catch (Exception degrade) {
                System.debug('SCRUM-497 website rule unavailable for this reader: ' + degrade.getMessage());
            }
        }
        // Rule C candidates: a record without a city has no city key to share, so its
        // candidates are the other city-less records (PO comment 24132). Third query, only
        // when such a record is actually being saved - governor: at most one SOQL per rule.
        Boolean cityless = false;
        for (Account rec : recs) {
            if (normCity(txt(rec.BillingCity)) == '') {
                cityless = true;
                break;
            }
        }
        if (cityless) {
            try {
                for (Account cand : [select Id, Name, BillingCity, Website from Account
                                     where BillingCity = null]) {
                    if (seen.add(cand.Id) && out.size() < MAX_CANDIDATES) {
                        out.add(cand);
                    }
                }
            } catch (Exception degrade) {
                System.debug('SCRUM-497 no-city name rule unavailable for this reader: ' + degrade.getMessage());
            }
        }
        return out;
    }

    // SOQL-free, DML-free pairing (unit-testable without org state).
    // dedupe = true drops a pair of a record with itself (ADR-7: Id exists on update/save).
    public static List<CustomerDuplicateRow> pairsFor(List<Account> left, List<Account> right, Boolean dedupe) {
        List<CustomerDuplicateRow> rows = new List<CustomerDuplicateRow>();
        for (Account a : left) {
            for (Account b : right) {
                if (dedupe && a.Id != null && a.Id == b.Id) {
                    continue;
                }
                if (pairHit(a, b)) {
                    rows.add(rowOf(a, b, hitReason(a, b)));
                }
            }
        }
        return rows;
    }

    // Cleanup list (ADR-10): derived on every opening, writes nothing.
    // Bucket keys are SORTED, so the row cap cuts the same rows on every opening (a Map's
    // key order is not stable; without this the cap moved pairs in and out of the list).
    // Pairs whose names belong to another ticket's fixture family are counted and named in
    // the stats, never listed: the list is the work a colleague has to clean up by hand (PO),
    // and 1919 fixture rows used to bury the 3 business pairs under the cap (R6).
    static List<String> FIXTURE_TOKENS = new List<String>{
        'test', 'probe', 'tempfirma', 'temp', 'seed', 'dummy', 'fake', 'e2e', 'scrum'
    };

    public static String fixtureFamily(String raw) {
        String n = txt(raw).toLowerCase();
        for (String token : FIXTURE_TOKENS) {
            if (n.contains(token)) {
                return token;
            }
        }
        return '';
    }

    public static List<CustomerDuplicateRow> overview() {
        return (List<CustomerDuplicateRow>) overviewDetailed(MAX_CANDIDATES).get('rows');
    }

    // Rows plus the bounds that made them: the page prints these, so a row count is never
    // read as a pair count (R6: the caps and the truncation have to be visible).
    public static Map<String, Object> overviewDetailed() {
        return overviewDetailed(MAX_CANDIDATES);
    }

    public static Map<String, Object> overviewDetailed(Integer limitRows) {
        List<CustomerDuplicateRow> rows = new List<CustomerDuplicateRow>();
        List<Account> all = new List<Account>();
        try {
            for (Account rec : [select Id, Name, BillingCity, Website from Account]) {
                all.add(rec);
            }
        } catch (Exception degrade) {
            System.debug('SCRUM-497 cleanup list unavailable for this reader: ' + degrade.getMessage());
            Map<String, Object> denied = new Map<String, Object>();
            denied.put('rows', rows);
            denied.put('scanned', 0);
            denied.put('limit', limitRows);
            denied.put('maxBucket', MAX_BUCKET);
            denied.put('truncated', false);
            denied.put('fixtureRows', 0);
            denied.put('fixtureFamilies', '');
            denied.put('notAvailableForReader', true);
            return denied;
        }
        Map<String, List<Account>> byCity = new Map<String, List<Account>>();
        Map<String, List<Account>> byWeb = new Map<String, List<Account>>();
        Map<String, List<Account>> byNameNoCity = new Map<String, List<Account>>();
        for (Account a : all) {
            String city = normCity(txt(a.BillingCity));
            if (city != '') {
                if (!byCity.containsKey(city)) { byCity.put(city, new List<Account>()); }
                if (byCity.get(city).size() < MAX_BUCKET) { byCity.get(city).add(a); }
            }
            String web = normWeb(txt(a.Website));
            if (web != '') {
                if (!byWeb.containsKey(web)) { byWeb.put(web, new List<Account>()); }
                byWeb.get(web).add(a);
            }
            if (city == '') {
                String nameKey = normName(txt(a.Name));
                if (nameKey != '') {
                    if (!byNameNoCity.containsKey(nameKey)) { byNameNoCity.put(nameKey, new List<Account>()); }
                    if (byNameNoCity.get(nameKey).size() < MAX_BUCKET) { byNameNoCity.get(nameKey).add(a); }
                }
            }
        }
        Set<String> seenPairs = new Set<String>();
        Map<String, Object> stats = new Map<String, Object>();
        stats.put('fixtureRows', 0);
        Set<String> families = new Set<String>();
        addUnique(rows, seenPairs, byCity, sortedKeys(byCity), 'NAME_CITY', limitRows, stats, families);
        addUnique(rows, seenPairs, byWeb, sortedKeys(byWeb), 'WEBSITE', limitRows, stats, families);
        addUnique(rows, seenPairs, byNameNoCity, sortedKeys(byNameNoCity), 'NAME_NO_CITY', limitRows, stats, families);
        stats.put('rows', rows);
        stats.put('scanned', all.size());
        stats.put('limit', limitRows);
        stats.put('maxBucket', MAX_BUCKET);
        stats.put('truncated', rows.size() >= limitRows);
        stats.put('fixtureFamilies', joinSorted(families));
        return stats;
    }

    // Bucket keys sorted alphabetically: the row cap then cuts the same rows every opening.
    private static List<String> sortedKeys(Map<String, List<Account>> buckets) {
        List<String> keys = new List<String>();
        for (String key : buckets.keySet()) {
            keys.add(key);
        }
        keys.sort();
        return keys;
    }

    private static String joinSorted(Set<String> values) {
        List<String> parts = new List<String>();
        for (String v : values) {
            parts.add(v);
        }
        parts.sort();
        return String.join(parts, ', ');
    }

    // One pass over the buckets in the sorted key order. A pair whose name belongs to a
    // fixture family is counted and its family recorded, never listed (R6).
    static void addUnique(List<CustomerDuplicateRow> rows, Set<String> seenPairs,
            Map<String, List<Account>> buckets, List<String> keys, String reason,
            Integer limitRows, Map<String, Object> stats, Set<String> families) {
        for (String key : keys) {
            List<Account> bucket = buckets.get(key);
            for (Integer i = 0; i < bucket.size(); i++) {
                for (Integer j = i + 1; j < bucket.size(); j++) {
                    Account a = bucket[i];
                    Account b = bucket[j];
                    Boolean hit = false;
                    if (reason == 'NAME_CITY') {
                        hit = nameRuleHit(a, b);
                    } else if (reason == 'WEBSITE') {
                        hit = websiteRuleHit(a, b);
                    } else {
                        hit = noCityNameRuleHit(a, b);
                    }
                    if (!hit) {
                        continue;
                    }
                    String familyA = fixtureFamily(a.Name);
                    String familyB = fixtureFamily(b.Name);
                    if (familyA != '' || familyB != '') {
                        families.add(familyA != '' ? familyA : familyB);
                        stats.put('fixtureRows', (Integer) stats.get('fixtureRows') + 1);
                        continue;
                    }
                    if (rows.size() >= limitRows) {
                        continue;
                    }
                    Account first = a;
                    Account second = b;
                    if (a.Id != null && b.Id != null && (String) a.Id > (String) b.Id) {
                        first = b;
                        second = a;
                    }
                    String pairKey = txt(first.Id) + '|' + txt(second.Id);
                    if (seenPairs.contains(pairKey)) {
                        continue;
                    }
                    seenPairs.add(pairKey);
                    rows.add(rowOf(first, second, reason));
                }
            }
        }
    }

    // ---------------------------------------------------------------- guard flow

    // Static state carried from the before phase to the after phase of one save event.
    static List<Account> pendingCandidates = new List<Account>();
    static List<Account> pendingSaved = new List<Account>();
    static Map<Id, List<CustomerDuplicateRow>> pendingPairs = new Map<Id, List<CustomerDuplicateRow>>();
    static Boolean seenInsert = false;
    static Boolean seenUpdate = false;
    static Boolean capReached = false;

    // before insert: the check runs BEFORE the save; pairs inside one batch are value-based
    // because the new records have no Id yet (ADR-7).
    public static void handleBeforeInsert(List<Account> recs) {
        seenInsert = true;
        for (Account rec : recs) {
            if (pendingSaved.size() < MAX_CANDIDATES) {
                pendingSaved.add(rec);
            } else {
                capReached = true;
            }
        }
        List<Account> cand = candidatesFor(recs);
        for (Account c : cand) {
            if (pendingCandidates.size() < MAX_CANDIDATES) {
                pendingCandidates.add(c);
            } else {
                capReached = true;
                break;
            }
        }
    }

    // before update: Ids exist → self-exclusion by Id (AC6).
    public static void handleBeforeUpdate(List<Account> recs) {
        seenUpdate = true;
        List<Account> cand = candidatesFor(recs);
        for (Account rec : recs) {
            List<CustomerDuplicateRow> rows = pairsFor(oneOf(rec), cand, true);
            // pairs inside the same update batch, Id-ordered so each pair appears once
            for (Account other : recs) {
                if (other.Id != null && other.Id != rec.Id
                    && (String) rec.Id < (String) other.Id && pairHit(rec, other)) {
                    rows.add(rowOf(rec, other, hitReason(rec, other)));
                }
            }
            if (rows.size() > 0) {
                pendingPairs.put(rec.Id, rows);
            }
        }
    }

    // after insert: record Ids exist → the links in the notification are real (AC1).
    public static void handleAfterInsert(List<Account> recs) {
        if (!seenInsert) {
            return;
        }
        List<CustomerDuplicateRow> rows = pairsFor(recs, pendingCandidates, true);
        // row ↔ row pairs inside one import batch (PO assumption 1), index-based so
        // a row is never paired with itself and never counted twice.
        rows.addAll(pairsWithinBatch(recs));
        dedupeRows(rows);
        Id actor = System.UserInfo.getUserId();
        Boolean bulkRun = recs.size() > 1;
        if (rows.size() > 0) {
            CustomerDuplicateReport job = new CustomerDuplicateReport(actor, rows, recs.size(), bulkRun, capReached);
            System.enqueueJob(job);
        }
    }

    public static void handleAfterUpdate(List<Account> recs) {
        if (!seenUpdate) {
            return;
        }
        Id actor = System.UserInfo.getUserId();
        for (Account rec : recs) {
            if (!pendingPairs.containsKey(rec.Id)) {
                continue;
            }
            CustomerDuplicateReport job = new CustomerDuplicateReport(actor, pendingPairs.get(rec.Id), 1, false, capReached);
            System.enqueueJob(job);
        }
    }

    // Index-based pairing inside one save batch: no self pair, no double pair (ADR-7).
    static List<CustomerDuplicateRow> pairsWithinBatch(List<Account> recs) {
        List<CustomerDuplicateRow> out = new List<CustomerDuplicateRow>();
        for (Integer i = 0; i < recs.size(); i++) {
            for (Integer j = i + 1; j < recs.size(); j++) {
                Account a = recs[i];
                Account b = recs[j];
                if (a.Id != null && a.Id == b.Id) {
                    continue;
                }
                if (pairHit(a, b)) {
                    out.add(rowOf(a, b, hitReason(a, b)));
                }
            }
        }
        return out;
    }

    // single-record helper (Apex has no list literal around a bare call)
    static List<Account> oneOf(Account rec) {
        List<Account> out = new List<Account>();
        out.add(rec);
        return out;
    }

    static void dedupeRows(List<CustomerDuplicateRow> rows) {
        Set<String> keys = new Set<String>();
        List<CustomerDuplicateRow> keep = new List<CustomerDuplicateRow>();
        for (CustomerDuplicateRow row : rows) {
            String key = (row.aId == null ? '' : (String) row.aId) + '|' + (row.bId == null ? '' : (String) row.bId);
            String rev = (row.bId == null ? '' : (String) row.bId) + '|' + (row.aId == null ? '' : (String) row.aId);
            if (row.aId != null && row.bId != null && (keys.contains(key) || keys.contains(rev))) {
                continue;
            }
            keys.add(key);
            keep.add(row);
        }
        rows.clear();
        rows.addAll(keep);
    }
}
