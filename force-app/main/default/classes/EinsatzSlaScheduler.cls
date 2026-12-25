/**
 * SCRUM-565: Scheduler fuer den naechtlichen SLA-/Warn-Batch (Design-
 * Komponente 4: Cron `0 30 1 * * ?`, Europa/Berlin-Kalendertage ueber
 * Feiertag__c). Shape exakt Haus CaseReminderScheduler.
 *
 * Scheduling (Test-Org): Developer fhrt System.schedule aus (Org-Step 5);
 * Evidenz = akzeptiert + AsyncApexJob nach erstem Lauf — CronTrigger/
 * ScheduledJob sind in der Test-Org nicht querybar (Haus 505).
 * Scheduling (Prod): DevOps beim Release.
 */
public without sharing class EinsatzSlaScheduler implements Schedulable {

    public static final String CRON = '0 30 1 * * ?';
    public static final String JOB_NAME = 'SCRUM565_EinsatzSlaBatch';

    public void execute(SchedulableContext sc) {
        Database.executeBatch(new EinsatzSlaBatch(), EinsatzSlaBatch.DEFAULT_BATCH_SIZE);
    }
}
