/**
 * SCRUM-564 Product Recall: daily deadline run (AC7).
 *
 * House shape: CaseReminderBatch — Database.Batchable<SObject>, QueryLocator
 * over the FULL candidate set, 200-chunks, short DML transaction per chunk,
 * `now` injectable per constructor for deterministic tests
 * (CaseReminderBatch(DateTime, Integer)).
 *
 * The candidate query is the service's (Not_Informed rows of Approved
 * recalls with a deadline and at least one flag still empty — keeps the
 * query small per design). Every chunk runs RecallDeadlineService.processChunk
 * with the SAME injected asOf, so one run is consistent across chunks.
 *
 * without sharing: deterministic over the Bestand, unabhaengig vom Sharing
 * des Scheduled-Users (house SCRUM-365/388/436). Ueberwindet OHNE SHARING
 * NICHT FLS -> der Executor braucht das Write-PS SCRUM564_Recall_System
 * (Edit-FLS auf allen systemgeschriebenen Feldern).
 *
 * Idempotenz: nur ungeflaggte Zeilen werden geflaggt; zweiter Lauf ohne
 * Datenaenderung toucht 0 Rows ("niemals zweimal", AC7).
 *
 * @author developer-agent
 * @date 2026-12-25
 */
public without sharing class RecallDeadlineBatch
        implements Database.Batchable<SObject>, Database.Stateful {

    public static final Integer DEFAULT_BATCH_SIZE = 200;

    private final DateTime asOf;
    private final Integer batchSize;

    public RecallDeadlineBatch() {
        this(System.now(), DEFAULT_BATCH_SIZE);
    }

    @TestVisible
    public RecallDeadlineBatch(DateTime asOf, Integer batchSize) {
        this.asOf = (asOf == null) ? System.now() : asOf;
        this.batchSize = (batchSize == null || batchSize <= 0) ? DEFAULT_BATCH_SIZE : batchSize;
    }

    public Database.QueryLocator start(Database.BatchableContext ctx) {
        return Database.getQueryLocator([
            SELECT Id, Recall__c, Recall__r.Name, Recall__r.Severity__c, Account__c,
                   Account__r.Name, Account__r.OwnerId, Account__r.Owner.Name,
                   Account__r.Owner.ManagerId, Account__r.Owner.Manager.Name,
                   Account__r.Owner.Manager.Email, Account__r.Owner.Email,
                   Status__c, Deadline_At__c, Reminder_Sent_At__c, Escalation_Sent_At__c
            FROM Recall_Customer__c
            WHERE Status__c = 'Not_Informed'
              AND Deadline_At__c != null
              AND Recall__r.Status__c = 'Approved'
              AND (Reminder_Sent_At__c = null OR Escalation_Sent_At__c = null)
        ]);
    }

    public void execute(Database.BatchableContext ctx, List<Recall_Customer__c> scope) {
        if (scope == null || scope.isEmpty()) {
            return;
        }
        RecallDeadlineService.processChunk(scope, asOf);
    }

    public void finish(Database.BatchableContext ctx) {
        System.debug('RecallDeadlineBatch: Lauf fertig, asOf=' + asOf);
    }
}
