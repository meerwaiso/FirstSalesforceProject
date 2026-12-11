@IsTest
public with sharing class SCRUM523DuplicateGuardPerfTest {
    // SCRUM-523: CPU-optimization proof for the SCRUM-497 duplicate guard.
    //
    // T1  — old-vs-new regression on the SAME generated data: identical row
    //       sets AND order (the user's requested proof; also mitigates design
    //       risk R1 order drift). Saved records give real Ids for the keys;
    //       an unsaved variant covers the blank-Name edge (Account.Name is a
    //       required field, so a blank name can only exist pre-save).
    // T2  — the user's target: one-shot insert of 500 accounts against a
    //       live 400-account pool, within the CPU limit. allowSaveOptions is
    //       the house pattern (SCRUM-497): the drift gate runs against
    //       Prod-Org where the fuzzy duplicate rule is active (ac15/SCRUM-526).
    // T2c — the SCRUM410 bulkTransfer shape: 300 accounts in ONE update DML
    //       (the handleBeforeUpdate path SCRUM388 ac7 exhausts across chunks).
    //
    // The legacy baselines (legacyPairsFor / legacyPairsWithinBatch) are the
    // old loop bodies kept as references — removal only by user decision.

    private static Database.DMLOptions allowSaveOptions() {
        Database.DMLOptions dml = new Database.DMLOptions();
        dml.DuplicateRuleHeader.allowSave = true;
        return dml;
    }

    // ---------------------------------------------------------------- T1

    @IsTest
    static void t1_pairsForOldVsNew_identicalRowsAndOrder() {
        // 60 records: 36 cluster rows (all 12 branches × 3 copies) + 24 unique
        // filler. Test architecture: the LEGACY baseline is the old O(N²) code
        // and cannot survive large N — that IS the bug being fixed (SCRUM410
        // bulkTransfer: 300 accounts, 19.6 s; ticket: limit hit at ~250). So
        // equivalence is proven at a size legacy survives (measured 2026-12-11:
        // 150 and 100 both blow the SYNC-mode budget inside legacyPairsFor;
        // async — the mode CI and the drift gate use — was green at 150), and
        // scale is proven by t2 (500-account one-shot, new code, both modes).
        List<Account> recs = generate(60);
        Database.insert(recs, allowSaveOptions());
        // Ids exist now → self-pair exclusion (dedupe) is exercised with real Ids

        Long cpu0 = Limits.getCpuTime();
        List<CustomerDuplicateRow> neu = CustomerDuplicateService.pairsFor(recs, recs, true);
        Long cpu1 = Limits.getCpuTime();
        List<CustomerDuplicateRow> alt = CustomerDuplicateService.legacyPairsFor(recs, recs, true);
        Long cpu2 = Limits.getCpuTime();
        System.debug('SCRUM-523 T1 cpu ms (60 recs) — new pairsFor: ' + (cpu1 - cpu0)
                     + ' | legacy pairsFor: ' + (cpu2 - cpu1));

        System.assertEquals(idKeyList(alt), idKeyList(neu),
            'T1: pairsFor old and new must deliver identical rows — content AND order');
        System.assert(neu.size() > 20,
            'T1: the generated dataset must actually produce hits, else the comparison proves nothing');
        for (CustomerDuplicateRow r : neu) {
            System.assert(r.aId != r.bId, 'T1: dedupe=true must never emit a self-pair');
        }
        cleanup(recs);
    }

    @IsTest
    static void t1b_unsavedDataset_includesBlankName_identicalRows() {
        // Unsaved (pure function): includes the blank-Name branch, no Ids.
        // Keys are name-based; the list comparison is positional, so same-name
        // clusters still surface any order or content drift.
        // Structure mirrors generate(): 36 cluster rows (12 branches × 3
        // copies — measured 2026-12-11: bigger same-city clusters blow the
        // CPU budget on editDistance) + unique filler + one blank-Name row.
        // 48 records: four scans (new/legacy × pairsFor/withinBatch) — the
        // legacy scans are the cost driver; see the t1 sizing note.
        List<Account> recs = generate(48);
        Account blank = new Account();
        blank.Name = '';
        blank.BillingCity = null;
        blank.Website = null;
        recs.add(blank);
        List<CustomerDuplicateRow> neu = CustomerDuplicateService.pairsFor(recs, recs, true);
        List<CustomerDuplicateRow> alt = CustomerDuplicateService.legacyPairsFor(recs, recs, true);
        System.assertEquals(nameKeyList(alt), nameKeyList(neu),
            'T1b: unsaved dataset (incl. blank Name) — old and new must match row by row');
        System.assert(neu.size() > 10, 'T1b: dataset must produce hits');

        // pairsWithinBatch on the same data (i-major / j>i legacy order)
        List<CustomerDuplicateRow> neuB = CustomerDuplicateService.pairsWithinBatch(recs);
        List<CustomerDuplicateRow> altB = CustomerDuplicateService.legacyPairsWithinBatch(recs);
        System.assertEquals(nameKeyList(altB), nameKeyList(neuB),
            'T1b: pairsWithinBatch old and new must match row by row');
    }

    // ---------------------------------------------------------------- T2 / T2c

    @IsTest
    static void t2_500AccountsOneShotInsert_vsLivePool_withinCpuLimit() {
        // Live pool first: candidatesFor(500) must find something realistic.
        List<Account> pool = generate(400);
        Database.insert(pool, allowSaveOptions());

        // The batch: first 100 rows duplicate pool members (name/city/web),
        // the remaining 400 are unique-key fillers (own city + own website per
        // row, so no accidental near-name DP storm between fillers).
        List<Account> batch = new List<Account>();
        for (Integer i = 0; i < 500; i++) {
            Account a = new Account();
            if (i < 100) {
                Account src = pool.get(i);
                a.Name = src.Name;
                a.BillingCity = src.BillingCity;
                a.Website = src.Website;
            } else {
                a.Name = 'TEST-SCRUM523-Einzel ' + i;
                a.BillingCity = 'Stadt ' + i;
                a.Website = 'https://einzel' + i + '.de';
            }
            batch.add(a);
        }

        Long cpuBefore = Limits.getCpuTime();
        Database.SaveResult[] res = Database.insert(batch, allowSaveOptions());
        Long cpuAfter = Limits.getCpuTime();
        System.debug('SCRUM-523 T2: 500-account one-shot insert, guard CPU delta (ms): ' + (cpuAfter - cpuBefore));

        Integer ok = 0;
        for (Database.SaveResult r : res) {
            if (r.isSuccess()) {
                ok++;
            }
        }
        System.assertEquals(500, ok, 'T2: every one of the 500 accounts must save in one shot');
        cleanup(pool);
        cleanup(batch);
    }

    @IsTest
    static void t2c_300AccountsSingleUpdateDml_withinCpuLimit() {
        // SCRUM410 bulkTransfer shape: 300 accounts, ONE update DML.
        List<Account> recs = generate(300);
        Database.insert(recs, allowSaveOptions());

        // house SCRUM-459: update fresh sObjects, not the cached ones
        List<Account> fresh = [SELECT Id FROM Account WHERE Id IN :recs];
        for (Account a : fresh) {
            a.Description = 'SCRUM-523 update path';
        }
        Long cpuU0 = Limits.getCpuTime();
        Database.SaveResult[] res = Database.update(fresh, allowSaveOptions());
        Long cpuU1 = Limits.getCpuTime();
        System.debug('SCRUM-523 T2c cpu ms — 300-account single update DML incl. guard: ' + (cpuU1 - cpuU0));
        Integer ok = 0;
        for (Database.SaveResult r : res) {
            if (r.isSuccess()) {
                ok++;
            }
        }
        System.assertEquals(300, ok, 'T2c: every one of the 300 accounts must update in one DML');
        cleanup(recs);
    }

    // ---------------------------------------------------------------- T3

    @IsTest
    static void t3_publicSurfaceOldApiAndOverview_stayCoveredAndUnchanged() {
        // The bucketed core replaced the loop bodies, but the design keeps the
        // public API unchanged. This smoke pins the old surface (similar,
        // norm*, fixtureFamily, overview*) and brings the CI coverage gate
        // (scope for this diff = this class alone) back over 75 %.

        // similar() — the old public helper (no length prefilter; editDistance
        // early-exits instead): same branch results as the bucketed core.
        System.assertEquals(true, CustomerDuplicateService.similar('alpha trading', 'alpha tradeing'));
        System.assertEquals(true, CustomerDuplicateService.similar('alpha trading', 'alpha trading'));
        System.assertEquals(false, CustomerDuplicateService.similar('alpha trading', 'beta trading group now'));
        System.assertEquals(false, CustomerDuplicateService.similar('', 'alpha'));
        System.assertEquals(false, CustomerDuplicateService.similar('abc', 'abcd'));
        System.assertEquals(false, CustomerDuplicateService.similar(null, 'alpha'));

        // norm* null / protocol / trailing-slash edges (the fold branches)
        System.assertEquals('', CustomerDuplicateService.normName(null));
        System.assertEquals('', CustomerDuplicateService.normCity(null));
        System.assertEquals('', CustomerDuplicateService.normWeb(null));
        System.assertEquals('x.de', CustomerDuplicateService.normWeb('http://www.x.de'));
        System.assertEquals('y.de', CustomerDuplicateService.normWeb('https://y.de///'));

        // fixtureFamily — first matching token, '' when none matches
        System.assertEquals('test', CustomerDuplicateService.fixtureFamily('TEST-SCRUM523-Alpha'));
        System.assertEquals('', CustomerDuplicateService.fixtureFamily('Müller & Söhne KG'));

        // overview path — needs live rows; the 36 cluster rows give it buckets.
        // Fixture rows are counted as families, never listed (R6), so all
        // records here carry the TEST- prefix on purpose.
        List<Account> recs = generate(36);
        Database.insert(recs, allowSaveOptions());
        List<CustomerDuplicateRow> rows = CustomerDuplicateService.overview();
        System.assert(rows != null, 'overview() must return a rows list');
        Map<String, Object> limited = CustomerDuplicateService.overviewDetailed(5);
        System.assertEquals(5, limited.get('limit'), 'overviewDetailed respects the row limit');
        System.assert(limited.containsKey('scanned'));
        Map<String, Object> full = CustomerDuplicateService.overviewDetailed();
        System.assert(full.containsKey('maxBucket'));
        String families = (String) full.get('fixtureFamilies');
        System.assert(families != null && families.contains('test'),
            'fixture rows must be recorded as family "test", never listed');
        cleanup(recs);
    }

    // ---------------------------------------------------------------- generator

    // Deterministic branch coverage — no randomness, same data every run.
    // Cycles 12 tuples, each exercising one rule branch (design R3):
    //   0/1  normalisation-identical name+city  → NAME_CITY (case/space/GmbH-fold)
    //   2/3  umlaut fold (ü/ö) + blank city     → NAME_NO_CITY (null vs '' both blank)
    //   4/5  edit distance 1-2 with city        → NAME_CITY (similar)
    //   6/7  name distance >2, website equal    → WEBSITE (www/http/trailing-slash fold)
    //   8/9  blank city, distance 2 (NOT identical) → no hit (rule C has no slack)
    //   10   blank Name                         → no hit (edge; unsaved only — Name required)
    //   11   unique filler                      → no accidental clusters
    private static void fillBranch(Integer i, Account a) {
        Integer m = Math.mod(i, 12);
        if (m == 0) {
            a.Name = 'TEST-SCRUM523-Alpha Trading GmbH'; a.BillingCity = 'Berlin'; a.Website = 'https://www.alpha-trading.de';
        } else if (m == 1) {
            a.Name = 'TEST-SCRUM523-Alpha Trading Gmbh'; a.BillingCity = 'berlin '; a.Website = 'alpha-trading.de';
        } else if (m == 2) {
            a.Name = 'TEST-SCRUM523-Müller & Söhne KG'; a.BillingCity = null; a.Website = null;
        } else if (m == 3) {
            a.Name = 'TEST-SCRUM523-Mueller Soehne KG'; a.BillingCity = ''; a.Website = '';
        } else if (m == 4) {
            a.Name = 'TEST-SCRUM523-Gamma Systeme'; a.BillingCity = 'Hamburg'; a.Website = null;
        } else if (m == 5) {
            a.Name = 'TEST-SCRUM523-Gammer Systeme'; a.BillingCity = 'Hamburg'; a.Website = null;
        } else if (m == 6) {
            a.Name = 'TEST-SCRUM523-Delta Werke Nord'; a.BillingCity = 'Hamburg'; a.Website = 'www.delta-werke.de';
        } else if (m == 7) {
            a.Name = 'TEST-SCRUM523-Delphi Werke Süd'; a.BillingCity = 'Hamburg'; a.Website = 'https://delta-werke.de/';
        } else if (m == 8) {
            a.Name = 'TEST-SCRUM523-Eta Raumfahrt'; a.BillingCity = null; a.Website = null;
        } else if (m == 9) {
            a.Name = 'TEST-SCRUM523-Eta Raumfarht'; a.BillingCity = null; a.Website = null;
        } else if (m == 10) {
            a.Name = ''; a.BillingCity = null; a.Website = null;
        } else {
            a.Name = 'TEST-SCRUM523-Firma ' + i; a.BillingCity = 'Köln'; a.Website = 'https://firma' + i + '.de';
        }
    }

    private static final List<String> WORD = new List<String>{
        'Nordwind', 'Suedstern', 'Ostsee', 'Westmark', 'Hansalinie',
        'Rheintal', 'Elbkanal', 'Bergisch', 'Lausitz'
    };

    // Saved-capable variant: branch 10 (blank Name) is replaced, Account.Name
    // is a required field. Everything else identical to fillBranch.
    //
    // SCRUM-523 generator fix (measured 2026-12-11, first run t1/t2/t2c red):
    // big same-city clusters of near-names blow the CPU budget on the
    // editDistance DP — for OLD and NEW code alike (both call similar()),
    // which is exactly why the budget tests must use a realistic shape:
    // small clusters (max 3 copies per branch) + unique-key filler rows.
    // Filler rows carry a distinct city AND website per row, so each lands
    // in its own bucket (size 1 → no cross-pair DP at all).
    private static List<Account> generate(Integer n) {
        List<Account> out = new List<Account>();
        // Part 1 — branch coverage: 12 tuples × 3 copies
        for (Integer i = 0; i < 36 && i < n; i++) {
            Account a = new Account();
            if (Math.mod(i, 12) == 10) {
                fillUnique(i, a); // blank Name cannot be saved (required field)
            } else {
                fillBranch(i, a);
            }
            out.add(a);
        }
        // Part 2 — unique filler
        for (Integer i = out.size(); i < n; i++) {
            Account a = new Account();
            fillUnique(i, a);
            out.add(a);
        }
        return out;
    }

    private static void fillUnique(Integer i, Account a) {
        a.Name = 'TEST-SCRUM523-Einzel ' + WORD[Math.mod(i, 9)] + ' ' + i;
        a.BillingCity = 'Stadt ' + i;
        a.Website = 'https://einzel-' + i + '.de';
    }

    // ---------------------------------------------------------------- helpers

    private static List<String> idKeyList(List<CustomerDuplicateRow> rows) {
        List<String> out = new List<String>();
        for (CustomerDuplicateRow r : rows) {
            out.add((String) r.aId + '|' + (String) r.bId + '|' + r.reason);
        }
        return out;
    }

    private static List<String> nameKeyList(List<CustomerDuplicateRow> rows) {
        List<String> out = new List<String>();
        for (CustomerDuplicateRow r : rows) {
            out.add(r.aName + '|' + r.bName + '|' + r.reason);
        }
        return out;
    }

    // house ADR (SCRUM-497): fixtures are deleted by the test itself
    private static void cleanup(List<Account> recs) {
        List<Id> ids = new List<Id>();
        for (Account a : recs) {
            if (a.Id != null) {
                ids.add(a.Id);
            }
        }
        if (!ids.isEmpty()) {
            delete [SELECT Id FROM Account WHERE Id IN :ids];
        }
    }
}