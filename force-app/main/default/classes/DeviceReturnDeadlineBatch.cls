/**
 * SCRUM-587 Customer returns: one-time overdue reminder (AC7).
 *
 * Candidates: open returns (Is_Open__c) whose Deadline_At__c has passed
 * and which carry no Reminder_Sent_At__c yet. Per candidate: exactly ONE
 * task for the record owner (PO assumption 1), WhatId = the return, due
 * today, and Reminder_Sent_At__c = now. "Never twice" is the flag itself
 * (house pattern Recall_Customer__c.Reminder_Sent_At__c, SCRUM-564).
 *
 * without sharing: deterministic over the Bestand regardless of the
 * scheduled user's sharing (house SCRUM-365/388/436/564). Overriding
 * WITHOUT SHARING does NOT override FLS -> the executor needs the write
 * permission set SCRUM587_Return_System (edit FLS on Reminder_Sent_At__c).
 *
 * Task DML: the scheduled users (devops-agent, Meerwais Osmani) are System
 * Administrators; fixture users in tests carry their own task access.
 *
 * @author developer-agent
 * @date 2027-01-01
 */
public without sharing class DeviceReturnDeadlineBatch
        implements Database.Batchable<SObject>, Database.Stateful {

    public static final Integer DEFAULT_BATCH_SIZE = 200;
    public static final String TASK_SUBJECT =
        'Retoure > 5 Arbeitstage ohne Entscheidung';

    private final DateTime asOf;
    private final Integer batchSize;

    public DeviceReturnDeadlineBatch() {
        this(System.now(), DEFAULT_BATCH_SIZE);
    }

    @TestVisible
    public DeviceReturnDeadlineBatch(DateTime asOf, Integer batchSize) {
        this.asOf = (asOf == null) ? System.now() : asOf;
        this.batchSize = (batchSize == null || batchSize <= 0) ? DEFAULT_BATCH_SIZE : batchSize;
    }

    public Database.QueryLocator start(Database.BatchableContext ctx) {
        return Database.getQueryLocator([
            SELECT Id, Name, OwnerId, Status__c, Deadline_At__c, Reminder_Sent_At__c
            FROM Device_Return__c
            WHERE Is_Open__c = true
              AND Deadline_At__c != null
              AND Deadline_At__c < :asOf
              AND Reminder_Sent_At__c = null
        ]);
    }

    public void execute(Database.BatchableContext ctx, List<Device_Return__c> scope) {
        if (scope == null || scope.isEmpty()) {
            return;
        }
        processChunk(scope, asOf);
    }

    public void finish(Database.BatchableContext ctx) {
        System.debug('DeviceReturnDeadlineBatch: Lauf fertig, asOf=' + asOf);
    }

    @TestVisible
    public static void processChunk(List<Device_Return__c> scope, DateTime asOf) {
        List<Task> tasks = new List<Task>();
        List<Device_Return__c> toFlag = new List<Device_Return__c>();
        for (Device_Return__c r : scope) {
            tasks.add(new Task(
                OwnerId = r.OwnerId,
                WhatId = r.Id,
                Status = 'Not Started',
                Priority = 'Normal',
                ActivityDate = asOf.date(),
                Subject = TASK_SUBJECT,
                Description = 'Automatische Erinnerung SCRUM-587: die Rücksendung '
                    + r.Name + ' ist seit ' + r.Deadline_At__c + ' ohne Entscheidung.'
            ));
            r.Reminder_Sent_At__c = asOf;
            toFlag.add(r);
        }
        if (!tasks.isEmpty()) {
            insert tasks;
        }
        if (!toFlag.isEmpty()) {
            update toFlag;
        }
    }
}