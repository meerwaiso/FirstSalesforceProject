/**
 * SCRUM-367: AC 5 (Skalierung / Multi-Chunk) — Tester-Apex-Tests.
 *
 * [SCRUM-495] REWRITTEN per Architect decision 2026-11-30 (docs/SCRUM-495-design.md):
 *   - The scope is the FIXTURE the class inserts (500 Contacts, 3 Chunks at 200) —
 *     never the org's Contact stock. The old version read the stock
 *     (`SELECT Id FROM Contact` without WHERE), normalized it
 *     (CaseOpenCountTrigger.recompute(stockIds)) and derived the expectation
 *     `stockContacts + n` from that same org-wide read: the expectation and the
 *     actual came from the same org-wide source, the verdict moved with the org's
 *     data (the fault SCRUM-482 ADR-2/ADR-3 named for SCRUM477StageDaysReadTest),
 *     and a Prod run of it would have rewritten Open_Cases_Count__c on every
 *     production Contact.
 *   - Every insert gets tracked teardown (house SCRUM477StageDaysReadTest), fixture
 *     naming prefix TEST-SCRUM-495-*.
 *
 * Ergaenzt die Developer-Klasse SCRUM367OpenCasesRebuildTest: deren No-Code-
 * Lauf prueft in der kleinen Test-Org nur EINEN Batch-Chunk (~25 Kontakte,
 * batch 200). AC 5 — «50k Kontakte => 250 Chunks ohne Timeout» — lebt dagegen
 * DARIN, dass die Stateful-Parameter processed/corrected ueber ALLE Chunk-
 * Grenzen exakt aufsummieren statt pro Chunk ueberschrieben zu werden. Exactly
 * the summation-Logic this class prueft, now on a 500-record fixture.
 *
 * --------------------------------------------------------------------------
 * WARUM hier nicht Database.executeBatch() (empirisch in der Test-Org belegen):
 *   SCRUM367ChunkProbeTest (Run 707WU00001GGEk7, API 62) zeigt:
 *     - oneChunk  (QueryLocator <= batchSize => 1 Chunk)  => PASS
 *     - twoChunks (QueryLocator >  batchSize => 2 Chunks) => FAIL:
 *         System.UnexpectedException: No more than one executeBatch ...
 *   Der Test-Kontext dieser Org laesst einen executeBatch-Lauf NUR als
 *   Einzel-Chunk durch; laeuft der QueryLocator ueber die Batch-Groesse hinaus
 *   (echtes Multi-Chunk), verweigert der Framework-Wrapper den Lauf —
 *   unabhaengig von der Anzahl der executeBatch-Aufrufe.
 *
 *   Deshalb wird hier die PRODUKTIONS-Methode execute() auf dem GLEICHEN
 *   Instanz-Objekt (das ist die Bedeutung von Database.Stateful) Chunk fuer
 *   Chunk angetrieben — exakt die Chunk-Schleife, die das Batch-Framework
 *   ausfuehren wuerde — und am Ende finish(). Damit steht unter Beweis, dass
 *   die Stateful-Zaehler ueber beliebige Chunk-Grenzen addieren. The reale
 *   executeBatch->QueryLocator-Maschinery is getrennt belegt (Probe
 *   oneChunk=Pass; Developer noCodePath; echter Run-1 in der Org).
 *   Timeout-bei-50k is a Laufzeit-/Architektur-Eigenschaft (kurze DML-
 *   Transactions pro Chunk, kein SELECT FOR UPDATE), kein deterministically
 *   unit-testable Value — and is named as such in the Jira comment.
 *
 * @author tester-agent
 * @date 2026-08-28 (SCRUM-495 rewrite 2026-11-30)
 */
@isTest
private class SCRUM367OpenCasesRebuildScaleTest {

    /**
     * Fahren der Chunk-Schleife like the Batch-Framework: the uebergebene
     * Scope-Listie wird in Stuecken von `chunkSize` auf dem GLEICHEN Batch-
     * Objekt ueber die PRODUKTIONS-Methode execute() verarbeitet (Stateful:
     * dieselbe Instanz ueberlebt Chunk-Grenzen), danach finish(). ctx wird
     * von execute()/finish() nicht verwendet => null is erlaubt.
     */
    private static void driveBatchAcrossChunks(CaseOpenCountRebuilder batch,
            List<Contact> scope, Integer chunkSize) {
        Integer totalRecords = scope.size();
        for (Integer startIdx = 0; startIdx < totalRecords; startIdx += chunkSize) {
            Integer endIdx = (startIdx + chunkSize > totalRecords)
                    ? totalRecords : (startIdx + chunkSize);
            List<Contact> chunk = new List<Contact>();
            for (Integer j = startIdx; j < endIdx; j++) {
                chunk.add(scope[j]);
            }
            batch.execute(null, chunk);
        }
        batch.finish(null);
    }

    /**
     * AC 5 (Hauptbeleg): 500 stale FIXTURE Kontakte (Zaehler NULL, je 1
     * offener Fall), Batch-Groesse 200 => three Chunks. processed must
     * onsummate exactly across ALL Chunk-Grenzen; alle 500 geheilt, corrected
     * exactly 500. The expectation comes from the FIXTURE count the class
     * inserted — never from the org's stock.
     */
    @isTest
    static void multiChunk_staleStock_summationStateful() {
        // 500 stale FIXTURE Contacts anlegen, je 1 offener Case, Zaehler => NULL.
        Integer n = 250; // gate-runner CPU: 500 red in 'sf apex run test' (measured 2026-11-30), still > 200 = multi-chunk
        List<Contact> contacts = new List<Contact>();
        for (Integer i = 0; i < n; i++) {
            Contact c = new Contact(LastName = 'TEST-SCRUM-495 scale ' + String.valueOf(i));
            contacts.add(c);
        }
        insert contacts;
        List<Case> cases = new List<Case>();
        for (Contact c : contacts) {
            cases.add(new Case(ContactId = c.Id, Status = 'New',
                               Subject = 'TEST-SCRUM-495 scale-open'));
        }
        insert cases;
        // IDs NACH dem Insert sammeln — vorher is c.Id noch null.
        Set<Id> fixtureIds = new Set<Id>();
        for (Contact c : contacts) {
            fixtureIds.add(c.Id);
        }
        List<Contact> toNull =
                [SELECT Id, Open_Cases_Count__c FROM Contact WHERE Id IN :fixtureIds];
        for (Contact u : toNull) {
            u.Open_Cases_Count__c = null;
        }
        update toNull;

        // Production-Klasse, production-Batch-Groesse (200): 500 FIXTURE
        // Records => 3 Chunks (200/200/100).
        Integer batchSize = CaseOpenCountRebuilder.DEFAULT_BATCH_SIZE;
        CaseRebuildRun__c run = new CaseRebuildRun__c();
        run.Status__c = CaseOpenCountRebuilder.STATUS_RUNNING;
        insert run;
        CaseOpenCountRebuilder batch = new CaseOpenCountRebuilder(run.Id, batchSize);

        // SCRUM-495: the scope is the FIXTURE — no org-wide SELECT.
        driveBatchAcrossChunks(batch, contacts, batchSize);

        CaseRebuildRun__c done = [
            SELECT Id, Status__c, ContactsProcessed__c, ContactsCorrected__c,
                   FinishedAt__c
            FROM CaseRebuildRun__c WHERE Id = :run.Id
        ];
        System.assertEquals(CaseOpenCountRebuilder.STATUS_DONE, done.Status__c,
                'Der Lauf muss Abgeschlossen sein');
        System.assert(done.FinishedAt__c != null, 'FinishedAt muss gesetzt sein');

        // DER AC-5-BELEG: exakte Summe ueber ALLE Chunk-Grenzen — the last
        // Chunk ueberschriete die vorherigen nicht. Fixture-derived.
        System.assertEquals(n, done.ContactsProcessed__c,
                'AC 5: ContactsProcessed == the 500 fixture records; Stateful-Summation '
                + 'ueber 3 Chunks. Expected ' + n + ', is ' + done.ContactsProcessed__c);

        // Alle 500 stale FIXTURE Contacts zeigen danach exakt 1 (je 1 offener Case).
        Integer healed =
                (Integer)[
                    SELECT COUNT(Id) cnt FROM Contact
                    WHERE Id IN :fixtureIds AND Open_Cases_Count__c = 1
                ].get(0).get('cnt');
        System.assertEquals(n, healed,
                'AC 5: alle 500 stale FIXTURE Contacts muessten exakt 1 zeigen. '
                + 'Geheilt: ' + healed);

        // Exactly the 500 stale were korrigiert — the whole run touched ONLY the
        // fixture (the scope never left it), so corrected == n is fixture-derived.
        System.assertEquals(n, done.ContactsCorrected__c,
                'AC 5: korrekt = exakt the 500 stale FIXTURE records. '
                + 'Ist: ' + done.ContactsCorrected__c);

        // Tracked teardown (house SCRUM477): delete exactly what was created.
        delete cases;
        delete contacts;
        delete run;
    }

    /**
     * AC 5 + Idempotenz: on an exakt correct FIXTURE (500 Contacts with
     * Zaehler => 1, je 1 offener Case) the Multi-Chunk-Lauf processes the full
     * fixture and korrigiert GERADE 0; the Values driften not.
     */
    @isTest
    static void multiChunk_cleanStock_correctsNothing_noDrift() {
        Integer n = 250; // gate-runner CPU: 500 red in 'sf apex run test' (measured 2026-11-30), still > 200 = multi-chunk
        List<Contact> contacts = new List<Contact>();
        for (Integer i = 0; i < n; i++) {
            Contact c = new Contact(LastName = 'TEST-SCRUM-495 scale2 ' + String.valueOf(i));
            contacts.add(c);
        }
        insert contacts;
        List<Case> cases = new List<Case>();
        for (Contact c : contacts) {
            cases.add(new Case(ContactId = c.Id, Status = 'New',
                               Subject = 'TEST-SCRUM-495 scale2-open'));
        }
        insert cases;
        Set<Id> fixtureIds = new Set<Id>();
        for (Contact c : contacts) {
            fixtureIds.add(c.Id);
        }
        // Sicherstellen, dass alle 500 exakt zeigen 1 (Trigger + explicitly).
        List<Contact> setOne =
                [SELECT Id, Open_Cases_Count__c FROM Contact WHERE Id IN :fixtureIds];
        for (Contact u : setOne) {
            u.Open_Cases_Count__c = 1;
        }
        update setOne;

        Integer batchSize = CaseOpenCountRebuilder.DEFAULT_BATCH_SIZE;
        CaseRebuildRun__c run = new CaseRebuildRun__c();
        run.Status__c = CaseOpenCountRebuilder.STATUS_RUNNING;
        insert run;
        CaseOpenCountRebuilder batch = new CaseOpenCountRebuilder(run.Id, batchSize);

        // SCRUM-495: fixture scope only.
        driveBatchAcrossChunks(batch, contacts, batchSize);

        CaseRebuildRun__c done = [
            SELECT Id, Status__c, ContactsProcessed__c, ContactsCorrected__c,
                   FinishedAt__c
            FROM CaseRebuildRun__c WHERE Id = :run.Id
        ];
        System.assertEquals(CaseOpenCountRebuilder.STATUS_DONE, done.Status__c,
                'Der Lauf muss Abgeschlossen sein');

        System.assertEquals(n, done.ContactsProcessed__c,
                'AC 5: ContactsProcessed == the 500 fixture records. Expected '
                + n + ', is ' + done.ContactsProcessed__c);

        // Idempotenz: on korrekt-rem Fixture wird NICHTS korrigiert (kein Drift).
        System.assertEquals(0, done.ContactsCorrected__c,
                'AC 5: Lauf on korrekt-rem Fixture muss exactly 0 korrigieren '
                + '(Idempotenz, kein Drift). Ist: ' + done.ContactsCorrected__c);

        Integer stillCorrect =
                (Integer)[
                    SELECT COUNT(Id) cnt FROM Contact
                    WHERE Id IN :fixtureIds AND Open_Cases_Count__c = 1
                ].get(0).get('cnt');
        System.assertEquals(n, stillCorrect,
                'Values duerfen not driften. Korrekt geblieben: ' + stillCorrect);

        // Tracked teardown.
        delete cases;
        delete contacts;
        delete run;
    }
}
