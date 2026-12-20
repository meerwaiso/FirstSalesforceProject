/**
 * [SCRUM-547] Controller für die LWC `salesRegionRealignment`
 * (RecordAction auf SalesRegionRealignment__c). Zwei Aktionen, keine
 * davon mit business-DML außerhalb der Engine:
 *   - startPreview(planId): Guard Status='Entwurf' (Freigabe ist bewusst
 *     KEIN Apex-Pfad — der Manager setzt Status__c über den Standard-Record,
 *     VR-1 erzwingt das Datum), enqueued RealignmentPreviewBatch.
 *   - retryErrors(planId): 'Fehler'-Zeilen des Plans zurück auf
 *     'Vorgesehen' + Error_Detail geleert, enqueuet den ersten
 *     Executor-Job der Kette (RealignmentExecutorJob, Revision R1 —
 *     Retry ist KEIN Batch-Pfad mehr; Aura-Kontext darf enqueueJob).
 *
 * without sharing (Haus-Präzedenz 410/521): die Vorschau zählt die
 * vollständige Lage — der auslösende Manager muss nicht selbst Read-Zugriff
 * auf jeden einzelnen Kunden haben.
 *
 * @author developer-agent
 * @date 2026-12-20
 */
public without sharing class RealignmentController {

    @AuraEnabled
    public static String startPreview(Id planId) {
        // LIST-Query statt Einzel-Zuweisung: eine Einzel-Zuweisung mit
        // LIMIT 1 wirft bei 0 Zeilen QueryException ('List has no rows'),
        // bevor der null-Guard greift — der Pfad war damit unerreichbar
        // (gemessen T12, Run 707WU00001bttB7). CI-Apex-Gate (Coverage)
        // verlangt den belegbaren Guard.
        List<SalesRegionRealignment__c> plans = [
            SELECT Id, Status__c
            FROM SalesRegionRealignment__c
            WHERE Id = :planId
            LIMIT 1
        ];
        if (plans.isEmpty()) {
            throw new AuraHandledException(
                'Der Umplanungs-Plan wurde nicht gefunden.');
        }
        SalesRegionRealignment__c plan = plans[0];
        if (plan.Status__c != 'Entwurf') {
            throw new AuraHandledException(
                'Die Vorschau ist nur im Entwurf möglich — dieser Plan steht bereits auf „'
                + plan.Status__c + '“.');
        }
        return String.valueOf(
            Database.executeBatch(new RealignmentPreviewBatch(planId), 25));
    }

    @AuraEnabled
    public static String retryErrors(Id planId) {
        List<Realignment_Move__c> errorRows = [
            SELECT Id
            FROM Realignment_Move__c
            WHERE Realignment__c = :planId AND Status__c = 'Fehler'
        ];
        if (errorRows.isEmpty()) {
            throw new AuraHandledException(
                'Dieser Plan hat keine Fehlerzeilen — es ist nichts zu wiederholen.');
        }
        for (Realignment_Move__c row : errorRows) {
            row.Status__c = 'Vorgesehen';
            row.Error_Detail__c = null;
        }
        update errorRows;
        // Retry über die Queueable-Kette (Revision R1): der erste Job
        // zieht alle 'Vorgesehen'-Zeilen des Plans, die Kette läuft von
        // selbst bis die Restliste leer ist.
        RealignmentExecutorJob.enqueue(planId);
        return 'Wiederholung gestartet.';
    }
}