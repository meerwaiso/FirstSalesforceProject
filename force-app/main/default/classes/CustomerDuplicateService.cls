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
    // SCRUM-523 L3: StringBuilder statt out += (pro Zeichen eine O(n²)-Allokation)
    // und Codepoint-Entscheidung via charAt statt substring pro Zeichen.
    // Gemessen 2026-12-11: Apex String.charAt(Integer) gibt einen INTEGER-
    // Codepoint zurück ('abc'.charAt(1) == 98, instanceof Integer) — die
    // Vergleichskette ist damit identisch, nur ohne Allokation pro Zeichen;
    // behaltene Zeichen brauchen für den Append weiter substring(i, i+1).
    //
    // SCRUM-570 Fast-Path: Ist JEDES Zeichen bereits im Keep-Set
    // (a-z, 0-9, plus '.' bei Domains), braucht der String weder Folding
    // noch Weglassen — das Normalisierte ist der Input selbst. Messgrund:
    // der ac20-2000er-Leaf-Insert normalisiert ~18k Strings pro
    // Klassendurchlauf (candidatesFor + After-Insert-Pairing), jeder über
    // Parts-Liste + substring pro Zeichen + Join (Log
    // 07LWU00000R5q1e2AB: Guard 8,68 s von 14,07 s Leaf-Phase).
    // Pass 1 scannt Codepoints via charAt (keine Allokation, Break beim
    // ersten Nicht-Keep-Zeichen); nur Strings, die tatsächlich Zeichen
    // verlieren oder falten müssen, laufen durch den Legacy-Parts-Walk —
    // identische Ausgabe (Pass 2 prüft dasselbe Keep-Prädikat auf dem
    // lower-Case-String; alle-Keep heißt: die Parts wären exakt die
    // Zeichen von low, der Join also low selbst).
    static String normalize(String raw, Boolean keepDot) {
        if (raw == null || raw == '') {
            return '';
        }
        Integer len = raw.length();
        Boolean allKeep = true;
        for (Integer i = 0; i < len; i++) {
            Integer cp = raw.charAt(i);
            if (!((cp >= 97 && cp <= 122) || (cp >= 48 && cp <= 57)
                  || (keepDot && cp == 46))) {
                allKeep = false;
                break;
            }
        }
        if (allKeep) {
            return raw;
        }
        String low = raw.toLowerCase();
        // SCRUM-570 Pass 2: nach dem Fold kann der String bereits im
        // Keep-Set sein ('Sc123' -> 'sc123', ac20-Cities) — dann sind die
        // Parts exakt die Zeichen von low und der Join low selbst.
        // Früh zurückschieben spart Parts-Liste + substring pro Zeichen
        // + Join; die Ausgabe ist identical (dasselbe Keep-Prädikat).
        Boolean lowAllKeep = true;
        Integer lowLen = low.length();
        for (Integer i = 0; i < lowLen; i++) {
            Integer cp = low.charAt(i);
            if (!((cp >= 97 && cp <= 122) || (cp >= 48 && cp <= 57)
                  || (keepDot && cp == 46))) {
                lowAllKeep = false;
                break;
            }
        }
        if (lowAllKeep) {
            return low;
        }
        // StringBuilder existiert in Apex NICHT (compile-gemessen 2026-12-11,
        // Invalid type); String.join(List<String>, String) existiert und ist
        // gemessen ('abc'). Tokens sammeln, einmal joinen — identischer
        // Ausgabe-String wie Legacy, eine Allokation statt einer pro Zeichen.
        List<String> parts = new List<String>();
        for (Integer i = 0; i < low.length(); i++) {
            Integer cp = low.charAt(i);
            if (cp == 228) { parts.add('ae'); }        // ä
            else if (cp == 246) { parts.add('oe'); }   // ö
            else if (cp == 252) { parts.add('ue'); }   // ü
            else if (cp == 223) { parts.add('ss'); }   // ß
            else if ((cp >= 97 && cp <= 122) || (cp >= 48 && cp <= 57)) {
                parts.add(low.substring(i, i + 1));    // a-z, 0-9
            }
            else if (keepDot && cp == 46) { parts.add('.'); }
        }
        return String.join(parts, '');
    }

    // Levenshtein with early exit (ADR-11 governor plan).
    // SCRUM-523 L3: zwei Zeilen einmal pro Aufruf allokieren und per
    // clear+refill wiederverwenden (Legacy: 2 Listen PRO Zeile) und
    // Codepoint-Vergleich via charAt (Integer, gemessen) statt substring
    // pro Zelle. Gleiches DP, gleicher Early-Exit, gleiche Distanzen.
    // SCRUM-529 L4 (CPU fix, user directive 2026-12-14): gemeinsames
    // Prefix+Suffix VOR dem DP wegschneiden — Levenshtein ist dagegen
    // invariant, die Distanzen sind exakt die gleichen — und Integer[]
    // statt List<Integer> (kein Boxen, kein clear/add-Dispatch pro Zelle).
    // Gemessen (Probe SCRUM529CpuProbeTest): die ac5_ac7-Replica brannte
    // 14.700 ms CPU — 25 Accounts mit GLEICHER Stadt pairingfen jedes
    // gleich-städtige Paar über einen vollen ~27x28-Zell-Scan (~5-10 ms
    // pro Paar, List<Integer>-Boxing), innerhalb- + verschachtelter
    // Guard-Lauf zusammen ~1300 Paare. Nach Trim: 1x1-Rest-Scans für
    // Near-Duplicate-Namen; p4 (unterschiedliche Städte, 0 DP-Aufrufe)
    // misst 243 ms — die Stadt-Gleichheit war das Eintrittstor.
    static Integer editDistance(String a, String b, Integer cap) {
        Integer la = a.length();
        Integer lb = b.length();
        if (Math.abs(la - lb) > cap) {
            return cap + 1;
        }
        // Gemeinsames Prefix wegschneiden (exakte Invarianz).
        Integer p = 0;
        while (p < la && p < lb && a.charAt(p) == b.charAt(p)) {
            p++;
        }
        // Gemeinsames Suffix wegschneiden (überlappt das Prefix-Reststück nicht).
        Integer sa = la;
        Integer sb = lb;
        while (sa > p && sb > p && a.charAt(sa - 1) == b.charAt(sb - 1)) {
            sa--;
            sb--;
        }
        String ra = a.substring(p, sa);
        String rb = b.substring(p, sb);
        Integer raLen = ra.length();
        Integer rbLen = rb.length();
        if (raLen == 0 || rbLen == 0) {
            // Reines Einfügen/Löschen: Distanz = Längendifferenz (exakt).
            Integer diff = Math.abs(raLen - rbLen);
            return diff > cap ? cap + 1 : diff;
        }
        if (Math.abs(raLen - rbLen) > cap) {
            return cap + 1;
        }
        Integer[] prev = new Integer[rbLen + 1];
        Integer[] cur = new Integer[rbLen + 1];
        for (Integer j = 0; j <= rbLen; j++) {
            prev[j] = j;
        }
        for (Integer i = 1; i <= raLen; i++) {
            cur[0] = i;
            Integer rowMin = i;
            Integer ca = ra.charAt(i - 1);
            for (Integer j = 1; j <= rbLen; j++) {
                Integer cost = (ca == rb.charAt(j - 1)) ? 0 : 1;
                Integer v = prev[j] + 1;
                Integer fromLeft = cur[j - 1] + 1;
                if (fromLeft < v) { v = fromLeft; }
                Integer fromDiag = prev[j - 1] + cost;
                if (fromDiag < v) { v = fromDiag; }
                cur[j] = v;
                if (v < rowMin) { rowMin = v; }
            }
            if (rowMin > cap) {
                return cap + 1;
            }
            Integer[] swap = prev;
            prev = cur;
            cur = swap;
        }
        return prev[rbLen];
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

    // SCRUM-523 L1: the rule predicates below delegate to the Norm-based core
    // (single source of truth — the N-variants take precomputed normalisations;
    // see the SCRUM-523 section above the row shape). Semantics unchanged:
    // each call normalises both accounts fresh, exactly like before.

    // Rule A: name similar AND same city, both cities non-blank (ADR-9).
    static Boolean nameRuleHit(Account a, Account b) {
        return nameRuleHitN(normOf(a), normOf(b));
    }

    // Rule C (PO decision, ticket comment 24132): both cities blank AND names IDENTICAL
    // after normalisation - no edit-distance slack, so the blank-city case stops being inert
    // (measured: 313 of 324 customers carry no BillingCity, so Rule A fires 0 times on live data).
    static Boolean noCityNameRuleHit(Account a, Account b) {
        return noCityNameRuleHitN(normOf(a), normOf(b));
    }

    // Rule B: same website, both non-blank.
    static Boolean websiteRuleHit(Account a, Account b) {
        return websiteRuleHitN(normOf(a), normOf(b));
    }

    public static Boolean pairHit(Account a, Account b) {
        return pairHitN(normOf(a), normOf(b));
    }

    // Own token per rule so the Tester can count pairs per rule (AC8).
    static String hitReason(Account a, Account b) {
        return hitReasonN(normOf(a), normOf(b));
    }

    // ---------------------------------------------------------------- SCRUM-523 L1/L2
    // Bucketed pairing core. The N-predicates take precomputed Norm values
    // (L1: once per account per invocation instead of six normalisations per
    // pair) and the pairings walk Rule-Key buckets (L2). Bucket membership IS
    // the exactness premise of the respective rule — nameRuleHit requires
    // equal non-blank cities, noCityNameRuleHit requires both blank plus
    // identical names, websiteRuleHit requires equal non-blank websites — so
    // comparing only within the bucket union is lossless. Ascending
    // right-index order reproduces the legacy row order exactly.

    private class Norm {
        String name;
        String city;
        String web;
    }

    private static Norm normOf(Account a) {
        Norm n = new Norm();
        n.name = normName(txt(a.Name));
        n.city = normCity(txt(a.BillingCity));
        n.web = normWeb(txt(a.Website));
        return n;
    }

    private static List<Norm> normsFor(List<Account> recs) {
        List<Norm> out = new List<Norm>();
        for (Account r : recs) {
            out.add(normOf(r));
        }
        return out;
    }

    static Boolean nameRuleHitN(Norm na, Norm nb) {
        if (na.city == '' || nb.city == '' || na.city != nb.city) {
            return false;
        }
        return similarN(na.name, nb.name);
    }

    static Boolean noCityNameRuleHitN(Norm na, Norm nb) {
        if (na.city != '' || nb.city != '') {
            return false;
        }
        return na.name != '' && nb.name != '' && na.name == nb.name;
    }

    static Boolean websiteRuleHitN(Norm na, Norm nb) {
        if (na.web == '' || nb.web == '') {
            return false;
        }
        return na.web == nb.web;
    }

    static Boolean pairHitN(Norm na, Norm nb) {
        return nameRuleHitN(na, nb)
            || noCityNameRuleHitN(na, nb)
            || websiteRuleHitN(na, nb);
    }

    // Rule order mirrors hitReason(Account, Account): A, then C, else B.
    static String hitReasonN(Norm na, Norm nb) {
        if (nameRuleHitN(na, nb)) {
            return 'NAME_CITY';
        }
        if (noCityNameRuleHitN(na, nb)) {
            return 'NAME_NO_CITY';
        }
        return 'WEBSITE';
    }

    // similar() with the length-difference prefilter hoisted (design L2):
    // identical results — editDistance already early-exits on |la-lb| > cap,
    // and the exact / shorter-than-4 guards are unchanged.
    static Boolean similarN(String x, String y) {
        if (x == '' || y == '') {
            return false;
        }
        if (x == y) {
            return true;
        }
        Integer shorter = (x.length() <= y.length()) ? x.length() : y.length();
        if (shorter < 4) {
            return false;
        }
        if (Math.abs(x.length() - y.length()) > MAX_EDIT_DISTANCE) {
            return false;
        }
        return editDistance(x, y, MAX_EDIT_DISTANCE) <= MAX_EDIT_DISTANCE;
    }

    private class Buckets {
        Map<String, List<Integer>> byCity = new Map<String, List<Integer>>();
        Map<String, List<Integer>> byWeb = new Map<String, List<Integer>>();
        Map<String, List<Integer>> byNameNoCity = new Map<String, List<Integer>>();
    }

    private static Buckets buildBuckets(List<Norm> rights) {
        Buckets b = new Buckets();
        for (Integer j = 0; j < rights.size(); j++) {
            Norm n = rights.get(j);
            if (n.city != '') {
                bucketAdd(b.byCity, n.city, j);
            }
            if (n.web != '') {
                bucketAdd(b.byWeb, n.web, j);
            }
            if (n.city == '' && n.name != '') {
                bucketAdd(b.byNameNoCity, n.name, j);
            }
        }
        return b;
    }

    private static void bucketAdd(Map<String, List<Integer>> m, String key, Integer idx) {
        if (!m.containsKey(key)) {
            m.put(key, new List<Integer>());
        }
        m.get(key).add(idx);
    }

    // Union of the three rule-relevant buckets for one left record, ascending
    // and deduplicated. The legacy loop walked the right list in its original
    // order, so sorted candidate indices reproduce the legacy row order.
    private static List<Integer> candidateIndices(Norm na, Buckets b) {
        List<Integer> out = new List<Integer>();
        if (na.city != '' && b.byCity.containsKey(na.city)) {
            out.addAll(b.byCity.get(na.city));
        }
        if (na.web != '' && b.byWeb.containsKey(na.web)) {
            out.addAll(b.byWeb.get(na.web));
        }
        if (na.city == '' && na.name != '' && b.byNameNoCity.containsKey(na.name)) {
            out.addAll(b.byNameNoCity.get(na.name));
        }
        out.sort();
        List<Integer> uniq = new List<Integer>();
        Integer last = -1;
        for (Integer idx : out) {
            if (idx != last) {
                uniq.add(idx);
                last = idx;
            }
        }
        return uniq;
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
        // SCRUM-570: die Citylessness-Prüfung (Rule C) läuft IM ERSTEN
        // Loop mit — vorher normalisierte sie jeden Record ein zweites
        // Mal in einem eigenen Loop (~200 normCity pro 200er-Chunk,
        // ac20: 10 Chunks). Gleiches Prädikat auf denselben Werten,
        // nur einmal berechnet; das Ergebnis (Boolean) ist identisch,
        // weil der alte Loop pro Record nur normCity(txt(BillingCity))
        // evaluated und hier dieselbe Funktion dasselbe Feld prüft.
        Boolean cityless = false;
        for (Account rec : recs) {
            String cityRaw = txt(rec.BillingCity);
            String city = normCity(cityRaw);
            if (city != '') {
                cityKeys.add(cityRaw);
            } else {
                cityless = true;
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
        // (SCRUM-570: das cityless-Boolean kommt jetzt aus dem ersten Loop oben.)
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
    // SCRUM-523: bucketed walk (L2) over the per-invocation Norm cache (L1) —
    // each right record is visited once per left record through the rule-key
    // buckets, in ascending index order, so the emitted rows are identical in
    // content AND order to the legacy full scan below.
    public static List<CustomerDuplicateRow> pairsFor(List<Account> left, List<Account> right, Boolean dedupe) {
        List<Norm> rightNorms = normsFor(right);
        Buckets buckets = buildBuckets(rightNorms);
        return bucketWalk(left, right, rightNorms, buckets, dedupe);
    }

    // The bucketed walk itself: per left record the candidates come from the
    // rule-key bucket union, ascending. Callers that pair the SAME right side
    // against many left records (handleBeforeUpdate pairs one record at a
    // time) build the right-side norms and buckets once and reuse them here.
    private static List<CustomerDuplicateRow> bucketWalk(List<Account> left, List<Account> right, List<Norm> rightNorms, Buckets rightBuckets, Boolean dedupe) {
        List<CustomerDuplicateRow> rows = new List<CustomerDuplicateRow>();
        for (Integer i = 0; i < left.size(); i++) {
            Account a = left.get(i);
            Norm na = normOf(a);
            for (Integer j : candidateIndices(na, rightBuckets)) {
                Account b = right.get(j);
                if (dedupe && a.Id != null && a.Id == b.Id) {
                    continue;
                }
                Norm nb = rightNorms.get(j);
                if (pairHitN(na, nb)) {
                    rows.add(rowOf(a, b, hitReasonN(na, nb)));
                }
            }
        }
        return rows;
    }

    // SCRUM-523 Referenz-Baseline — Neu-vs-Legacy-Vergleich für
    // SCRUM523DuplicateGuardPerfTest; Entfernen nur durch User-Entscheidung
    // (design "Referenz-Implementation"). Der heutige Loop-Body: voller
    // O(left×right)-Scan, frische Normalisierung pro Paar via pairHit.
    // Darf den neuen Code nicht aufrufen; der neue ruft das nicht auf.
    @TestVisible
    static List<CustomerDuplicateRow> legacyPairsFor(List<Account> left, List<Account> right, Boolean dedupe) {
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

    // SCRUM-539 AK1 measurement: explicit counters so "the rollup-only update
    // triggers no candidate/normalize work" is provable, not claimed. Tests
    // read these after resetGuardCounters()/resetGuardState(); production
    // never resets them.
    @TestVisible
    static Integer guardWorkRuns = 0;       // invocations that did candidate work
    @TestVisible
    static Integer guardWorkRecords = 0;    // records normalized in those invocations
    @TestVisible
    static Integer guardSkippedRuns = 0;    // invocations where every record was irrelevant
    @TestVisible
    static Integer guardSkippedRecords = 0; // records skipped as irrelevant

    @TestVisible
    static void resetGuardCounters() {
        guardWorkRuns = 0;
        guardWorkRecords = 0;
        guardSkippedRuns = 0;
        guardSkippedRecords = 0;
    }

    // Full state reset so test methods are deterministic regardless of
    // whether the framework carries statics across methods.
    @TestVisible
    static void resetGuardState() {
        seenInsert = false;
        seenUpdate = false;
        reportEnqueued = false;
        capReached = false;
        pendingPairs.clear();
        resetGuardCounters();
    }
    static Boolean capReached = false;
    // SCRUM-529: at most ONE duplicate-notification job per transaction,
    // shared by BOTH paths (insert collects its rows, update consumes
    // pendingPairs; whichever runs first enqueues, the nested one stays
    // silent — the rows are the same pairs re-normalised).
    static Boolean reportEnqueued = false;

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
    // SCRUM-523: the inner same-batch loop is bucketed now — it was O(n²)
    // with fresh normalisation per pair and is the path SCRUM388 ac7 (1000
    // updates in 50er-Chunks) and SCRUM410 bulkTransfer (300 in one DML)
    // exhaust. Id-ordering rule and self-exclusion stay exactly as before.
    public static void handleBeforeUpdate(List<Account> recs, Map<Id, Account> oldMap) {
        seenUpdate = true;
        // SCRUM-539: a record whose dup-relevant fields did not change in this
        // update cannot form a NEW duplicate pair — its Norm would equal the
        // stored one. Skip the candidate/normalize/bucket work for it. The
        // relevance list is derived from what Norm actually consumes
        // (normOf: Name, BillingCity, Website), not guessed. Measured trigger:
        // the SCRUM-538 rollup recalc writes rollup fields in 41 chunks of 50;
        // every chunk used to re-normalize 50 records for nothing (SCRUM-538
        // ac20, CI run 50315211353: CPU limit exceeded in the guard).
        List<Account> relevant = new List<Account>();
        Integer irrelevant = 0;
        for (Account rec : recs) {
            Account old = oldMap == null ? null : oldMap.get(rec.Id);
            if (old == null
                || rec.Name != old.Name
                || rec.BillingCity != old.BillingCity
                || rec.Website != old.Website) {
                relevant.add(rec);
            } else {
                irrelevant++;
            }
        }
        if (relevant.isEmpty()) {
            guardSkippedRuns++;
            guardSkippedRecords += irrelevant;
            return;
        }
        // SCRUM-539: count the irrelevant records of a MIXED chunk too —
        // AK1 demands an explicit counter, and a chunk that is mostly
        // irrelevant (the 538 recalc shape) must still show its skipped
        // records, not only its worked ones.
        guardSkippedRecords += irrelevant;
        guardWorkRuns++;
        guardWorkRecords += relevant.size();
        List<Account> cand = candidatesFor(relevant);
        List<Norm> recNorms = normsFor(relevant);
        Buckets recBuckets = buildBuckets(recNorms);
        // SCRUM-523: the candidate side is normalised and bucketed ONCE per
        // invocation — the legacy per-record pairsFor(oneOf(rec), cand) re-
        // normalised up to MAX_CANDIDATES accounts for EVERY record, which is
        // the O(n²)-with-query-cost path SCRUM388 ac7 exhausts across its
        // 20 chunks.
        List<Norm> candNorms = normsFor(cand);
        Buckets candBuckets = buildBuckets(candNorms);
        for (Integer i = 0; i < relevant.size(); i++) {
            Account rec = relevant.get(i);
            Norm rn = recNorms.get(i);
            List<CustomerDuplicateRow> rows = bucketWalk(oneOf(rec), cand, candNorms, candBuckets, true);
            // pairs inside the same update batch, Id-ordered so each pair appears once
            for (Integer j : candidateIndices(rn, recBuckets)) {
                if (j == i) {
                    continue;
                }
                Account other = relevant.get(j);
                Norm otherNorm = recNorms.get(j);
                if (other.Id != null && other.Id != rec.Id
                    && (String) rec.Id < (String) other.Id
                    && pairHitN(rn, otherNorm)) {
                    rows.add(rowOf(rec, other, hitReasonN(rn, otherNorm)));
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
            // SCRUM-529: shared per-transaction flag — if the scoring
            // service's re-write already enqueued this transaction's
            // notification (nested update path), stay silent. One job max.
            if (reportEnqueued) {
                return;
            }
            reportEnqueued = true;
            CustomerDuplicateReport job = new CustomerDuplicateReport(actor, rows, recs.size(), bulkRun, capReached);
            System.enqueueJob(job);
        }
    }

    public static void handleAfterUpdate(List<Account> recs, Map<Id, Account> oldMap) {
        if (!seenUpdate) {
            return;
        }
        Id actor = System.UserInfo.getUserId();
        // SCRUM-529 (user directive 2026-12-14): ONE job per transaction for
        // the update path, mirroring handleAfterInsert (which already batches:
        // "rows.size() > 0 -> a single job"). The previous per-record enqueue
        // was the measured source of the queue storm: a Name-only update of
        // paired accounts enqueued one job per record (probe: 3 paired
        // accounts -> +5 jobs across outer + service-rewrite invocations;
        // the whole-stock recompute hit "Too many queueable jobs: 51").
        // Batch/queueable context tolerates at most ONE additional enqueue per
        // transaction (measured ": 2"), so per-record here also killed the
        // Rebuilder chunks. pendingPairs.remove() consumes each record's rows
        // so a nested invocation (the scoring service re-writing the same
        // accounts) never re-enqueues the same pairs; a per-transaction flag
        // keeps the total at <= 1 even when both invocations collect rows.
        List<CustomerDuplicateRow> rows = new List<CustomerDuplicateRow>();
        for (Account rec : recs) {
            List<CustomerDuplicateRow> recRows = pendingPairs.remove(rec.Id);
            if (recRows != null) {
                rows.addAll(recRows);
            }
        }
        if (rows.isEmpty()) {
            return;
        }
        if (reportEnqueued) {
            // A notification for this transaction is already on its way; these
            // rows are the same pairs re-normalised by a nested invocation.
            return;
        }
        dedupeRows(rows);
        reportEnqueued = true;
        Boolean bulkRun = recs.size() > 1;
        CustomerDuplicateReport job = new CustomerDuplicateReport(actor, rows, recs.size(), bulkRun, capReached);
        System.enqueueJob(job);
    }

    // Index-based pairing inside one save batch: no self pair, no double pair (ADR-7).
    // SCRUM-523: same bucketed walk as pairsFor — per i the candidates come
    // from the bucket union restricted to j > i, ascending, so the legacy
    // i-major/j-minor row order is preserved.
    @TestVisible
    static List<CustomerDuplicateRow> pairsWithinBatch(List<Account> recs) {
        List<CustomerDuplicateRow> out = new List<CustomerDuplicateRow>();
        List<Norm> norms = normsFor(recs);
        Buckets buckets = buildBuckets(norms);
        for (Integer i = 0; i < recs.size(); i++) {
            Account a = recs.get(i);
            Norm na = norms.get(i);
            for (Integer j : candidateIndices(na, buckets)) {
                if (j <= i) {
                    continue;
                }
                Account b = recs.get(j);
                Norm nb = norms.get(j);
                if (a.Id != null && a.Id == b.Id) {
                    continue;
                }
                if (pairHitN(na, nb)) {
                    out.add(rowOf(a, b, hitReasonN(na, nb)));
                }
            }
        }
        return out;
    }

    // SCRUM-523 Referenz-Baseline — see legacyPairsFor. Der heutige Loop-Body:
    // voller O(n²/2)-Scan mit frischer Normalisierung pro Paar.
    @TestVisible
    static List<CustomerDuplicateRow> legacyPairsWithinBatch(List<Account> recs) {
        List<CustomerDuplicateRow> out = new List<CustomerDuplicateRow>();
        for (Integer i = 0; i < recs.size(); i++) {
            for (Integer j = i + 1; j < recs.size(); j++) {
                Account a = recs.get(i);
                Account b = recs.get(j);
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
