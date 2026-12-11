@IsTest
private class SCRUM523LiveOrgRegressionTest {
    // SCRUM-523 (PR #255) — Regression der Duplicate-Warnungen gegen LIVE-Org-Daten.
    // Architect-Anweisung (Jira 24577): Alt-vs-Neu auf echten Test-Org-Accounts,
    // nicht nur auf generierten Fixtures (t1/t1b in SCRUM523DuplicateGuardPerfTest).
    //
    // Design:
    // - Sample: die ersten 60 Accounts per ORDER BY Name — deterministisch;
    //   Duplikat-Familien teilen Namenspraefixe, landen also beieinander im Sample.
    // - 60 ist die Groesse, bei der der legacy O(n^2)-Scan das Sync-CPU-Budget
    //   uebersteht (T1-Lehre: 100 Recs liessen ihn bereits dagegen laufen).
    // - Read-only: kein DML, keine Savepoint-Abhaengigkeit.
    // - Keine datenabhaengigen Asserts (Row-Zahl > 0 etc.): das Drift Gate fährt
    //   die Tests in Prod-Org-Validierung, wo die Daten anders sind. Die Aequivalenz
    //   muss fuer JEDE Datenlage gelten — das ist genau die Regressionssage.
    //   Probe 2026-12-11 (Test-Org): 333 Accounts, org-wide 6322 Warnungs-Rows
    //   (neuer Code), dieses Sample allein 1902 Rows — der Test laeuft heute
    //   also nicht leer.
    //
    // Verglichen wird beides: pairsFor (Kandidaten-Pfad, inkl. Reihenfolge auf
    // steigendem Right-Index — die L2-Garantie) und pairsWithinBatch (Trigger-Pfad,
    // i-major/j-minor-Ordnung).

    static List<Account> liveSample() {
        return [SELECT Id, Name, BillingCity, Website FROM Account ORDER BY Name LIMIT 60];
    }

    static void assertRowsIdentical(List<CustomerDuplicateRow> neu,
                                    List<CustomerDuplicateRow> alt,
                                    String ctx) {
        System.assertEquals(alt.size(), neu.size(),
            ctx + ': row count must match legacy exactly');
        for (Integer i = 0; i < neu.size(); i++) {
            CustomerDuplicateRow n = neu.get(i);
            CustomerDuplicateRow o = alt.get(i);
            System.assertEquals(o.aId, n.aId, ctx + ' row ' + i + ' aId');
            System.assertEquals(o.aName, n.aName, ctx + ' row ' + i + ' aName');
            System.assertEquals(o.aCity, n.aCity, ctx + ' row ' + i + ' aCity');
            System.assertEquals(o.aWeb, n.aWeb, ctx + ' row ' + i + ' aWeb');
            System.assertEquals(o.bId, n.bId, ctx + ' row ' + i + ' bId');
            System.assertEquals(o.bName, n.bName, ctx + ' row ' + i + ' bName');
            System.assertEquals(o.bCity, n.bCity, ctx + ' row ' + i + ' bCity');
            System.assertEquals(o.bWeb, n.bWeb, ctx + ' row ' + i + ' bWeb');
            System.assertEquals(o.reason, n.reason, ctx + ' row ' + i + ' reason');
        }
    }

    @IsTest(SeeAllData = true)
    static void liveOrg_sample60_pairsFor_oldVsNew_identicalRowsAndOrder() {
        List<Account> recs = liveSample();
        System.assert(recs.size() >= 10,
            'Precondition: org must hold at least 10 accounts, found ' + recs.size());
        System.debug('SCRUM-523 LiveOrg sample size: ' + recs.size());

        Test.startTest();
        List<CustomerDuplicateRow> neu = CustomerDuplicateService.pairsFor(recs, recs, true);
        List<CustomerDuplicateRow> alt = CustomerDuplicateService.legacyPairsFor(recs, recs, true);
        Test.stopTest();

        System.debug('SCRUM-523 LiveOrg pairsFor rows — new: ' + neu.size()
                     + ' | legacy: ' + alt.size());
        // Mengen- UND Reihenfolge-Gleichheit (aufsteigender Right-Index, L2-Garantie)
        assertRowsIdentical(neu, alt, 'pairsFor live-org');
    }

    @IsTest(SeeAllData = true)
    static void liveOrg_sample60_pairsWithinBatch_oldVsNew_identicalRowsAndOrder() {
        List<Account> recs = liveSample();
        System.assert(recs.size() >= 10,
            'Precondition: org must hold at least 10 accounts, found ' + recs.size());

        Test.startTest();
        List<CustomerDuplicateRow> neu = CustomerDuplicateService.pairsWithinBatch(recs);
        List<CustomerDuplicateRow> alt = CustomerDuplicateService.legacyPairsWithinBatch(recs);
        Test.stopTest();

        System.debug('SCRUM-523 LiveOrg withinBatch rows — new: ' + neu.size()
                     + ' | legacy: ' + alt.size());
        assertRowsIdentical(neu, alt, 'pairsWithinBatch live-org');
    }
}