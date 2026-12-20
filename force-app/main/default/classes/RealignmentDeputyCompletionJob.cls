/**
 * [SCRUM-547] Stellvertreter-Kompletion als gekettete Queueable-Jobs
 * (Revision R1, ADR-2 — gleicher Grund wie der Executor: der 527-Trigger
 * enqueued bei Owner-Wechsel offener Opportunities einen Batch, und
 * Database.executeBatch ist aus Batch-Execute verboten; Queueable fehlt in
 * der Verbots-Enumerierung, gemessen 2026-12-20).
 *
 * Der Nightly-Lauf führt Zeilen in Status 'Stellvertretung' zum eigentlichen
 * Zielverantwortlicher zurück, dessen Abwesenheitsfenster geschlossen ist.
 * Ein Job = eine Transaktion = ein Chunk von 20 Zeilen (Id-Cursor, ORDER BY
 * Id); bleibt eine Restliste, wird der nächste Chunk gekettet.
 *
 * STATELESS wie AbsenceSyncHandler (SCRUM-457): bei jedem Lauf wird
 * Absence__c neu gelesen (Winner-Regel über RealignmentService.
 * loadAbsenceStates) — Storno, Verlängerung und "eine von mehreren
 * Abwesenheiten fiel weg" folgen ohne zweiten Schreibpfad. Ein Wechsel des
 * Stellvertreters mitten im Fenster ändert die bereits zugewiesene Zeile
 * NICHT (bewusst einfach, D-6).
 *
 * Fenster noch offen => Zeile unverändert (Warten). Fenster geschlossen =>
 * Umzug auf Target_Owner__c mit Savepoint je Zeile und gleichem
 * Fehlerhandling wie der Executor (Zeile -> 'Fehler', retryable).
 * Zeilen-Updates als frische Teil-SObjects (Haus 459).
 *
 * Die SCRUM-457-Komponente selbst wird HIER NICHT geändert (deren
 * AC7-Hardrule: dort wird nie ein Owner geschrieben).
 *
 * @author developer-agent
 * @date 2026-12-20
 */
public without sharing class RealignmentDeputyCompletionJob implements Queueable {

    /** Chunk-Größe — wie der Executor (Design §5). */
    public static final Integer CHUNK = 20;

    /** null = erster Job der Kette; sonst Max-Id des vorherigen Chunks. */
    private final Id lastId;

    public RealignmentDeputyCompletionJob() {
        this.lastId = null;
    }

    private RealignmentDeputyCompletionJob(Id lastId) {
        this.lastId = lastId;
    }

    /** Einstieg für den Scheduler (Haus-Form CampaignRollupJob.enqueue). */
    public static void enqueue() {
        System.enqueueJob(new RealignmentDeputyCompletionJob());
    }

    public void execute(QueueableContext ctx) {
        List<Realignment_Move__c> moveRows = queryChunk();
        if (moveRows.isEmpty()) {
            return; // Kettenende — der Completion-Job stempelt keinen Plan.
        }

        Set<Id> targetOwners = new Set<Id>();
        Set<Id> accountIds = new Set<Id>();
        for (Realignment_Move__c row : moveRows) {
            if (row.Target_Owner__c != null) {
                targetOwners.add(row.Target_Owner__c);
            }
            if (row.Account__c != null) {
                accountIds.add(row.Account__c);
            }
        }
        Map<Id, RealignmentService.AbsenceState> absence =
            RealignmentService.loadAbsenceStates(targetOwners);

        // Offene Arbeit des Chunks VORAB gruppieren (keine SOQL im Loop).
        Map<Id, List<Opportunity>> oppsByAccount = new Map<Id, List<Opportunity>>();
        for (Opportunity o : [
                SELECT Id, AccountId, OwnerId
                FROM Opportunity
                WHERE AccountId IN :accountIds AND IsClosed = false]) {
            if (!oppsByAccount.containsKey(o.AccountId)) {
                oppsByAccount.put(o.AccountId, new List<Opportunity>());
            }
            oppsByAccount.get(o.AccountId).add(o);
        }
        Map<Id, List<Case>> casesByAccount = new Map<Id, List<Case>>();
        for (Case c : [
                SELECT Id, AccountId, OwnerId
                FROM Case
                WHERE AccountId IN :accountIds AND IsClosed = false]) {
            if (!casesByAccount.containsKey(c.AccountId)) {
                casesByAccount.put(c.AccountId, new List<Case>());
            }
            casesByAccount.get(c.AccountId).add(c);
        }
        Map<Id, List<Task>> tasksByAccount = new Map<Id, List<Task>>();
        for (Task t : [
                SELECT Id, WhatId, OwnerId
                FROM Task
                WHERE WhatId IN :accountIds AND IsClosed = false
                  AND WhatId != null]) {
            if (!tasksByAccount.containsKey(t.WhatId)) {
                tasksByAccount.put(t.WhatId, new List<Task>());
            }
            tasksByAccount.get(t.WhatId).add(t);
        }

        List<Realignment_Move__c> rowUpdates = new List<Realignment_Move__c>();
        Id maxId = null;

        for (Realignment_Move__c row : moveRows) {
            maxId = row.Id; // ORDER BY Id => letzte Zeile = Max-Id
            RealignmentService.AbsenceState state = absence.get(row.Target_Owner__c);
            if (state != null && state.absent) {
                continue; // Fenster noch offen — warten (stateless neu gelesen)
            }
            if (row.Target_Owner__c == null || row.Account__c == null) {
                continue; // nichts/targetlos — Zeile bleibt, wie sie ist
            }
            Savepoint sp = Database.setSavepoint();
            try {
                Id finalOwner = row.Target_Owner__c;
                update new Account(Id = row.Account__c, OwnerId = finalOwner);
                List<Opportunity> opps = oppsByAccount.get(row.Account__c);
                if (opps != null && !opps.isEmpty()) {
                    List<Opportunity> fresh = new List<Opportunity>();
                    for (Opportunity o : opps) {
                        fresh.add(new Opportunity(Id = o.Id, OwnerId = finalOwner));
                    }
                    update fresh;
                }
                List<Case> cases = casesByAccount.get(row.Account__c);
                if (cases != null && !cases.isEmpty()) {
                    List<Case> fresh = new List<Case>();
                    for (Case c : cases) {
                        fresh.add(new Case(Id = c.Id, OwnerId = finalOwner));
                    }
                    update fresh;
                }
                List<Task> tasks = tasksByAccount.get(row.Account__c);
                if (tasks != null && !tasks.isEmpty()) {
                    List<Task> fresh = new List<Task>();
                    for (Task t : tasks) {
                        fresh.add(new Task(Id = t.Id, OwnerId = finalOwner));
                    }
                    update fresh;
                }
                // FRISCHES Teil-SObject statt Mutation der gequeryten
                // Instanz (Haus 459).
                rowUpdates.add(new Realignment_Move__c(Id = row.Id,
                    Status__c = 'Verschoben', Final_Owner__c = finalOwner,
                    Moved_At__c = Datetime.now(), Error_Detail__c = null));
            } catch (Exception ex) {
                Database.rollback(sp);
                rowUpdates.add(new Realignment_Move__c(Id = row.Id,
                    Status__c = 'Fehler',
                    Error_Detail__c = truncate(
                        'Rückführung zum Zielverantwortlichen fehlgeschlagen: '
                        + ex.getMessage())));
            }
        }

        if (!rowUpdates.isEmpty()) {
            update rowUpdates;
        }
        System.debug('SCRUM-547 COMPLETION: ' + moveRows.size()
            + ' Stellvertretungs-Zeilen geprüft, ' + rowUpdates.size()
            + ' geschrieben');

        // ACHTUNG Haus-Falle (gemessen 2026-12-20, Probe 547): ein lokales
        // 'chunk' kollidiert mit der Konstante 'CHUNK' — Apex lost beide
        // als denselben Bezeichner auf. Lokale Variable heißt 'moveRows'.
        if (moveRows.size() == CHUNK) {
            // Mögliche Restliste — nächsten Chunk ketten.
            System.enqueueJob(new RealignmentDeputyCompletionJob(maxId));
        }
    }

    private List<Realignment_Move__c> queryChunk() {
        String sql = 'SELECT Id, Realignment__c, Account__c, Target_Owner__c, '
            + 'Deputy__c, Previous_Owner__c '
            + 'FROM Realignment_Move__c '
            + 'WHERE Status__c = \'Stellvertretung\'';
        if (lastId != null) {
            sql += ' AND Id > :lastId';
        }
        sql += ' ORDER BY Id LIMIT ' + CHUNK;
        // Database.query liefert List<SObject> — expliziter Cast je Zeile
        // (kein impliziter Downcast, gemessen 2026-12-20).
        List<Realignment_Move__c> result = new List<Realignment_Move__c>();
        for (SObject so : Database.query(sql)) {
            result.add((Realignment_Move__c) so);
        }
        return result;
    }

    private static String truncate(String text) {
        if (text == null) {
            return null;
        }
        return (text.length() > 255) ? text.substring(0, 255) : text;
    }
}