/**
 * [SCRUM-547] Executor-Batch: zieht die affected Kunden zum Wirksamkeits-
 * datum — pro Kunde ATOMAR (ADR-2: Savepoint je Zeile, nicht das
 * SCRUM-410-Ein-Transaktions-Modell; die Fehlerliste verlangt
 * Pro-Kunden-Isolation).
 *
 * Auswahl: nur Zeilen mit Status 'Vorgesehen' (der nächtliche Wiederauflauf
 * kann so keine Zeile doppelt ziehen). Darin:
 *   - Decision 'Offen' + NICHT Key Account  -> zieht
 *   - Decision 'Offen' + Key Account        -> zieht NICHT (bleibt
 *     'Vorgesehen', Entscheidungsliste ist der Manager-Pflichtpfad)
 *   - Decision 'Übertragen'                 -> zieht (explizite Entscheidung)
 *   - Decision 'Behalten'                   -> kein Umzug, Engine setzt
 *     Status 'Ausgeschlossen' (Design: Behalten => beim nächsten Lauf
 *     excluded)
 *
 * Pro Zeile: Savepoint -> Abwesenheit des Ziel-Owners prüfen
 * (RealignmentService.loadAbsenceStates, EIN SELECT je Charge, Winner-Regel
 * wie AbsenceSyncHandler):
 *   - anwesend            => Owner = Target_Owner__c, Status 'Verschoben'
 *   - abwesend + Deputy   => Owner = Stellvertreter, Status 'Stellvertretung'
 *   - abwesend + kein Deputy => Zeile 'Fehler' (D-6, retryable), Kunde bleibt
 *   - Exception           => Database.rollback(savepoint), Zeile 'Fehler'
 *
 * Geschrieben wird AUSSCHLIESSLICH OwnerId auf Account/Opportunity/Case/Task
 * (Haus 410/483: keine Status-/Frist-Felder — Construct-by-Construction);
 * abgeschlossene Arbeit wird nie geladen und bleibt beim Bearbeiter.
 *
 * Governor (Design §5): Scope 20. Pro Charge: 3 Child-SELECTs + 1
 * Absence-SELECT + ≤ 5 DML-Statements/Zeile × 20 = ≤ 100 — unter dem
 * DML-Statement-Limit 150 mit Margin (Rollback setzt Limits NICHT zurück).
 *
 * finish(): Plan-Stempel Executed_At__c; 'Abgeschlossen' nur wenn keine
 * Zeile in (Vorgesehen, Fehler) mehr steht; dann RealignmentNotify.
 *
 * @author developer-agent
 * @date 2026-12-20
 */
// House-Pattern (AccountLastContactRebuilder): Batchable<SObject> +
// typisierter scope in execute — ein typisierter Batchable<T> verlangt
// Iterable<T> von start, was der QueryLocator nicht liefert (gemessen:
// "must implement the method System.Iterable<T> ... start").
public without sharing class RealignmentExecutorBatch
    implements Database.Batchable<SObject> {

    /** Deutscher Satz für D-6 (kein Stellvertreter) — House 483: Text(255). */
    public static final String ERR_KEIN_DEPUTY =
        'Zielverantwortlicher abwesend, kein Stellvertreter hinterlegt';

    private final Id planId;

    public RealignmentExecutorBatch(Id planId) {
        this.planId = planId;
    }

    public Database.QueryLocator start(Database.BatchableContext bc) {
        return Database.getQueryLocator([
            SELECT Id, Account__c, Previous_Owner__c, Target_Owner__c,
                   Status__c, Decision__c, Is_Key_Account__c
            FROM Realignment_Move__c
            WHERE Realignment__c = :planId AND Status__c = 'Vorgesehen'
        ]);
    }

    // WICHTIG: Signatur MUSS List<SObject> sein — bei Batchable<SObject>
    // ist das eine Überladung, die die Plattform NIE aufruft (gemessen
    // 2026-12-20: execute lief nie, Zeilen blieben 'Vorgesehen').
    // Haus-Pattern AccountLastContactRebuilder: SObject + Cast im Loop.
    public void execute(Database.BatchableContext bc, List<SObject> scopeRaw) {
        if (scopeRaw == null || scopeRaw.isEmpty()) {
            return;
        }
        List<Realignment_Move__c> scope =
            new List<Realignment_Move__c>();
        for (SObject so : scopeRaw) {
            scope.add((Realignment_Move__c) so);
        }

        // Kind-Arbeit der Charge VORAB gruppieren (keine SOQL im Loop).
        // Abgeschlossene Records werden nie geladen -> bleiben beim Bearbeiter.
        Set<Id> accountIds = new Set<Id>();
        Set<Id> targetOwners = new Set<Id>();
        for (Realignment_Move__c row : scope) {
            if (row.Account__c != null) {
                accountIds.add(row.Account__c);
            }
            if (row.Target_Owner__c != null) {
                targetOwners.add(row.Target_Owner__c);
            }
        }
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

        // Abwesenheit je Ziel-Owner: EIN SELECT je Charge (SYSTEM_MODE —
        // das Absence-Schema gehört SCRUM-457/487, nicht diesem Ticket).
        Map<Id, RealignmentService.AbsenceState> absence =
            RealignmentService.loadAbsenceStates(targetOwners);

        List<Realignment_Move__c> rowUpdates = new List<Realignment_Move__c>();

        for (Realignment_Move__c row : scope) {
            // FRISCHE Teil-SObjects für alle Zeilen-Schreibpfade (Haus 459:
            // update auf einer QueryLocator-Instanz schreibt JEDES Feld —
            // auch ungewählte — und löscht sie damit ungewollt; gemessen
            // 2026-12-20).
            // 'Behalten' ist eine Manager-Entscheidung: kein Umzug, der
            // Status wird hier auf 'Ausgeschlossen' gezogen.
            if (row.Decision__c == 'Behalten') {
                rowUpdates.add(new Realignment_Move__c(Id = row.Id,
                    Status__c = 'Ausgeschlossen', Error_Detail__c = null));
                continue;
            }
            // Key Account ohne Entscheidung zieht NIE automatisch.
            if (row.Is_Key_Account__c && row.Decision__c == 'Offen') {
                continue;
            }
            if (row.Target_Owner__c == null || row.Account__c == null) {
                rowUpdates.add(new Realignment_Move__c(Id = row.Id,
                    Status__c = 'Fehler',
                    Error_Detail__c = truncate(
                        'Zeile unvollständig: Kunde oder Zielverantwortlicher fehlt.')));
                continue;
            }

            Savepoint sp = Database.setSavepoint();
            try {
                RealignmentService.AbsenceState state = absence.get(row.Target_Owner__c);
                Id finalOwner = row.Target_Owner__c;
                String rowStatus = 'Verschoben';
                Id deputyStamp = null;
                if (state != null && state.absent) {
                    if (state.deputyId == null) {
                        // D-6: kein Stellvertreter -> Fehler (retryable),
                        // Kunde bleibt, wie er ist.
                        rowUpdates.add(new Realignment_Move__c(Id = row.Id,
                            Status__c = 'Fehler',
                            Error_Detail__c = truncate(ERR_KEIN_DEPUTY)));
                        continue;
                    }
                    finalOwner = state.deputyId;
                    rowStatus = 'Stellvertretung';
                    deputyStamp = state.deputyId;
                }

                // 1) Account-Owner — frisches Teil-SObject (Haus 459).
                update new Account(Id = row.Account__c, OwnerId = finalOwner);

                // 2) Offene Opportunities der Zeile — je 1 Bulk-Update.
                List<Opportunity> opps = oppsByAccount.get(row.Account__c);
                if (opps != null && !opps.isEmpty()) {
                    List<Opportunity> fresh = new List<Opportunity>();
                    for (Opportunity o : opps) {
                        fresh.add(new Opportunity(Id = o.Id, OwnerId = finalOwner));
                    }
                    update fresh;
                }

                // 3) Offene Cases der Zeile (D-2: ziehen mit).
                List<Case> cases = casesByAccount.get(row.Account__c);
                if (cases != null && !cases.isEmpty()) {
                    List<Case> fresh = new List<Case>();
                    for (Case c : cases) {
                        fresh.add(new Case(Id = c.Id, OwnerId = finalOwner));
                    }
                    update fresh;
                }

                // 4) Offene Aufgaben der Zeile (WhatId = Kunde).
                List<Task> tasks = tasksByAccount.get(row.Account__c);
                if (tasks != null && !tasks.isEmpty()) {
                    List<Task> fresh = new List<Task>();
                    for (Task t : tasks) {
                        fresh.add(new Task(Id = t.Id, OwnerId = finalOwner));
                    }
                    update fresh;
                }

                rowUpdates.add(new Realignment_Move__c(Id = row.Id,
                    Status__c = rowStatus, Final_Owner__c = finalOwner,
                    Moved_At__c = Datetime.now(), Error_Detail__c = null,
                    Deputy__c = deputyStamp));
            } catch (Exception ex) {
                // Atomarität je Kunde (ADR-2): der Kunde bleibt EXAKT wie er
                // war, die Zeile wandert in die Fehlerliste.
                Database.rollback(sp);
                rowUpdates.add(new Realignment_Move__c(Id = row.Id,
                    Status__c = 'Fehler',
                    Error_Detail__c = truncate('Umzug fehlgeschlagen: '
                        + ex.getMessage()),
                    Final_Owner__c = null, Deputy__c = null,
                    Moved_At__c = null));
            }
        }

        if (!rowUpdates.isEmpty()) {
            update rowUpdates;
        }
        System.debug('SCRUM-547 EXEC plan ' + planId + ': '
            + scope.size() + ' Zeilen verarbeitet, '
            + rowUpdates.size() + ' Statusgeschrieben');
    }

    public void finish(Database.BatchableContext bc) {
        // Plan-Stempel + Abschlusszustand + Benachrichtigung (Design §2.3/2.8).
        // Effective_Date__c wird hier NICHT gelesen: der Runner-User trägt
        // das Feld nicht (Write-PS = Maschinen-Felder), und der Stempel
        // braucht es nicht.
        SalesRegionRealignment__c plan = [
            SELECT Id, Name, Status__c
            FROM SalesRegionRealignment__c
            WHERE Id = :planId
        ];
        plan.Executed_At__c = Datetime.now();

        AggregateResult open = [
            SELECT COUNT(Id) cnt
            FROM Realignment_Move__c
            WHERE Realignment__c = :planId
              AND (Status__c = 'Vorgesehen' OR Status__c = 'Fehler')
        ];
        Integer stillOpen = (Integer) open.get('cnt');
        if (stillOpen == 0) {
            plan.Status__c = 'Abgeschlossen';
        }
        update plan;

        // Benachrichtigung zum Ausführungszeitpunkt (ADR-7/D-5): was
        // tatsächlich bewegt wurde, nicht was geplant war.
        RealignmentNotify.enqueueForPlan(planId);
    }

    /** Error_Detail__c ist Text(255) — deutsche Sätze können länger werden. */
    private static String truncate(String text) {
        if (text == null) {
            return null;
        }
        return (text.length() > 255) ? text.substring(0, 255) : text;
    }
}