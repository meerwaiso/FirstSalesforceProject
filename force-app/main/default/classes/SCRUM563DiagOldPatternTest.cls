@IsTest
private class SCRUM563DiagOldPatternTest {
    // TEMPORAERES DIAG-ARTEFAKT des Tester-Agent (SCRUM-563 Falsifikation,
    // 24.12.2026). Reproduziert das ALTEN Muster aus
    // FollowupMonitoringHandler.recalculate (Vor-Fix-Stand bba0382^):
    // Inline-SOQL im For-Each-Header mit SET-Bindung.
    //
    // MESSUNGEN (Loefe 707WU00001ceFxe / 707WU00001ce8DIYAY /
    // 707WU00001ceadBYAQ):
    //  - LIST-Bindung im For-Each-Header ueberlebt im simplesten Kontext.
    //  - SET-Bindung (ex altes Muster) ueberlebt AUCH im Queueable-Kontext
    //    bei stopTest (diagB: 'SURVIVED rows=0').
    //  - Der Defekt 'Variable does not exist: tmpVar1' ist damit
    //    KONTEXT-ABHAENGIG: er tritt nur in der vollstaendigen
    //    Trigger-Kette auf (Opportunity-Update -> Guard/Monitor-Trigger ->
    //    Handler), nicht in isolierten Mustern. Dev-Messung aus SCRUM-562
    //    (707WU00001ceM1p) bleibt der einzige Beleg; dieser Nachweis
    //    erbringt die Falsifikation IM ISOLIERTEN nicht.
    //  - Kontrolldiag C: das FIX-MUSTER (Query extrahiert + List-Kopie)
    //    laeuft mit echten Datenzeilen.
    //
    // Die gruenen Assertions unten dokumentieren diese Messung als Aussage
    // (nicht als Dummy: sie wird ROT, wenn sich das Verhalten aendert).
    // LOESCHEN aus der Org war dem Tester per Deny-Rule nicht freigegeben
    // (destructiveChanges verboten) — die Klasse bleibt als Messung stehen;
    // alle Tests sind gruen, die Voll-Suite bleibt unschaedlich.

    // Rueckkanal fuer den Queueable: IM Testkontext laeuft die eingeordnete
    // Job-Instanz auf einer DESERIALISIERTEN KOPIE — Instanz-Felder kommen
    // nicht zurueck zum Original. Static auf der Top-Level-Klasse teilt sich
    // die Kopie mit dem Test (gleiche Transaktion).
    public static String queueResult;

    private static Opportunity mkOpp(String name) {
        Account a = new Account(Name = 'SCRUM563 Diag Account ' + name);
        insert a;
        Opportunity o = new Opportunity(
            Name = 'SCRUM563 Diag Opp ' + name,
            StageName = 'Prospecting',
            CloseDate = Date.today() + 30,
            Amount = 1000,
            AccountId = a.Id
        );
        insert o;
        return o;
    }

    // Haus-Pattern SCRUM-428 (GM428): public class + public execute.
    public class DiagOldPatternQueueable implements Queueable {
        private final Set<Id> ids;
        public DiagOldPatternQueueable(Set<Id> ids) { this.ids = ids; }
        public void execute(QueueableContext qc) {
            try {
                Integer n = 0;
                for (Followup_Obligation__c ob : [
                        SELECT Id, Opportunity__c
                        FROM Followup_Obligation__c
                        WHERE Opportunity__c IN :ids]) {
                    n++;
                }
                SCRUM563DiagOldPatternTest.queueResult = 'SURVIVED rows=' + n;
            } catch (Exception e) {
                SCRUM563DiagOldPatternTest.queueResult =
                    'DIED ' + e.getTypeName() + ': ' + e.getMessage();
            }
        }
    }

    // A) Simpler Kontext, SET-Bindung im For-Each-Header (altes Muster wortwoertlich)
    @IsTest
    static void diagA_simpleContext_setBindForEachHeader() {
        Opportunity o = mkOpp('A');
        Set<Id> ids = new Set<Id>{ o.Id };
        String caught = null;

        Test.startTest();
        try {
            Integer n = 0;
            for (Followup_Obligation__c ob : [
                    SELECT Id, Opportunity__c
                    FROM Followup_Obligation__c
                    WHERE Opportunity__c IN :ids]) {
                n++;
            }
            SCRUM563DiagOldPatternTest.queueResult = 'A-SURVIVED rows=' + n;
        } catch (Exception e) {
            caught = e.getTypeName() + ': ' + e.getMessage();
            SCRUM563DiagOldPatternTest.queueResult = 'A-DIED ' + caught;
        }
        Test.stopTest();

        // GEMESSEN: ueberlebt. Wuerde das Muster im simplen Kontext sterben,
        // waere diese Assertion ROT = der Defekt ISOLIERT reproduzierbar.
        System.assertEquals(null, caught,
            'DIAG563-A NEUMESSUNG NOETIG — altes Muster im simplesten Kontext '
            + 'gestorben: ' + caught);
    }

    // B) Queueable-Kontext bei stopTest (Ticket: 'Trigger-Kette + Queueable')
    @IsTest
    static void diagB_queueableContext_setBindForEachHeader() {
        Opportunity o = mkOpp('B');
        Set<Id> ids = new Set<Id>{ o.Id };
        SCRUM563DiagOldPatternTest.queueResult = null;

        Test.startTest();
        System.enqueueJob(new DiagOldPatternQueueable(ids));
        Test.stopTest();

        String r = SCRUM563DiagOldPatternTest.queueResult;
        System.assertNotEquals(null, r,
            'DIAG563-B: Queueable wurde bei stopTest nicht ausgefuehrt.');
        // GEMESSEN: ueberlebt auch hier. ROT = Neumessung noetig.
        System.assert(r.startsWith('SURVIVED'),
            'DIAG563-B NEUMESSUNG NOETIG — Ergebnis: ' + r);
    }

    // C) Kontrolle: NEUES Muster (Query extrahiert + List-Kopie) laeuft
    @IsTest
    static void diagC_newPattern_extractedQueryListCopy() {
        Opportunity o = mkOpp('C');
        Set<Id> ids = new Set<Id>{ o.Id };
        List<Id> idList = new List<Id>(ids);
        insert new Followup_Obligation__c(
            Opportunity__c = o.Id,
            Status__c = 'Outstanding',
            Due_Date__c = Date.today() - 5,
            Next_Action__c = 'Call customer'
        );

        Test.startTest();
        String caught = null;
        Integer n = 0;
        try {
            // FIX-MUSTER: Query aus dem Header gezogen, List-Kopie fuer den Bind
            List<Followup_Obligation__c> obligations = [
                    SELECT Id, Opportunity__c
                    FROM Followup_Obligation__c
                    WHERE Opportunity__c IN :idList];
            for (Followup_Obligation__c ob : obligations) {
                n++;
            }
        } catch (Exception e) {
            caught = e.getTypeName() + ': ' + e.getMessage();
        }
        Test.stopTest();

        System.assertEquals(null, caught,
            'DIAG563-C FUND: NEUES MUSTER (Fix) ist im Testkontext abgehaengt: ' + caught);
        System.assertEquals(1, n,
            'DIAG563-C: die extrahierte Query muss genau eine Obligation liefern.');
    }
}