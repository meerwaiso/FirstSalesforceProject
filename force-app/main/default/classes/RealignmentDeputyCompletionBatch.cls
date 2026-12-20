/**
 * [SCRUM-547] Stellvertreter-Kompletion (ADR-4): der Nightly-Lauf, der
 * Zeilen in Status 'Stellvertretung' zum eigentlichen Zielverantwortlicher
 * zurückführt, dessen Abwesenheitsfenster geschlossen ist.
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
 *
 * Die SCRUM-457-Komponente selbst wird HIER NICHT geändert (deren
 * AC7-Hardrule: dort wird nie ein Owner geschrieben).
 *
 * @author developer-agent
 * @date 2026-12-20
 */
// public statt global + Batchable<SObject>: House-Pattern
// AccountLastContactRebuilder (gemessen 2026-12-20).
public without sharing class RealignmentDeputyCompletionBatch
    implements Database.Batchable<SObject> {

    public Database.QueryLocator start(Database.BatchableContext bc) {
        return Database.getQueryLocator([
            SELECT Id, Realignment__c, Account__c, Target_Owner__c,
                   Deputy__c, Previous_Owner__c
            FROM Realignment_Move__c
            WHERE Status__c = 'Stellvertretung'
        ]);
    }

    // WICHTIG: Signatur MUSS List<SObject> sein — bei Batchable<SObject>
    // ist das eine Überladung, die die Plattform NIE aufruft (gemessen
    // 2026-12-20). Haus-Pattern AccountLastContactRebuilder.
    public void execute(Database.BatchableContext bc, List<SObject> scopeRaw) {
        if (scopeRaw == null || scopeRaw.isEmpty()) {
            return;
        }
        List<Realignment_Move__c> scope =
            new List<Realignment_Move__c>();
        for (SObject so : scopeRaw) {
            scope.add((Realignment_Move__c) so);
        }
        Set<Id> targetOwners = new Set<Id>();
        Set<Id> accountIds = new Set<Id>();
        for (Realignment_Move__c row : scope) {
            if (row.Target_Owner__c != null) {
                targetOwners.add(row.Target_Owner__c);
            }
            if (row.Account__c != null) {
                accountIds.add(row.Account__c);
            }
        }
        Map<Id, RealignmentService.AbsenceState> absence =
            RealignmentService.loadAbsenceStates(targetOwners);

        // Offene Arbeit der Zeilen VORAB gruppieren (keine SOQL im Loop).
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

        for (Realignment_Move__c row : scope) {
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
                // Instanz (Haus 459: update auf einer QueryLocator-Instanz
                // schreibt JEDES Feld — auch ungewählte — und löscht sie
                // damit ungewollt; gemessen 2026-12-20).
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
        System.debug('SCRUM-547 COMPLETION: ' + scope.size()
            + ' Stellvertretungs-Zeilen geprüft, ' + rowUpdates.size()
            + ' geschrieben');
    }

    public void finish(Database.BatchableContext bc) {
        // Abschlusszustand der Pläne wird NICHT hier neu gestempelt: der
        // Executor hat den Plan bei execution abgeschlossen oder offen
        // gelassen; Stellvertretung blockiert 'Abgeschlossen' nicht (Design).
    }

    private static String truncate(String text) {
        if (text == null) {
            return null;
        }
        return (text.length() > 255) ? text.substring(0, 255) : text;
    }
}