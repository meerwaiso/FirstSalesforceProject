/**
 * [SCRUM-547] Executor als GECKETTETE Queueable-Jobs (Revision R1, ADR-2):
 * ein Job = eine Transaktion = ein Chunk von 20 Zeilen. Zieht die affected
 * Kunden zum Wirksamkeitsdatum — pro Kunde ATOMAR (Savepoint je Zeile,
 * nicht das SCRUM-410-Ein-Transaktions-Modell; die Fehlerliste verlangt
 * Pro-Kunden-Isolation).
 *
 * Warum NICHT Batchable (gemessen 2026-12-20, Ticket-Kommentar 24907):
 * OpportunityForecastTrigger (SCRUM-527) enqueued bei Owner-Wechsel
 * offener Opportunities ForecastRecalcBatch über Database.executeBatch —
 * aus Batch-Execute-Kontext verboten (System.AsyncException, zweimal in
 * Test-Org gemessen). Queueable fehlt in der Enumeration verbotener
 * Kontexte der Plattform (batch start / batch execute / future); Haus-
 * Präzedenz SCRUM-410 CustomerTransferJob (Queueable, gleiche Owner-
 * Wanderung).
 *
 * Auswahl: nur Zeilen mit Status 'Vorgesehen' (der nächtliche Wiederauflauf
 * kann so keine Zeile doppelt ziehen). Darin:
 *   - Decision 'Offen' + NICHT Key Account  -> zieht
 *   - Decision 'Offen' + Key Account        -> zieht NICHT (bleibt
 *     'Vorgesehen', Entscheidungsliste ist der Manager-Pflichtpfad)
 *   - Decision 'Übertragen'                 -> zieht (explizite Entscheidung)
 *   - Decision 'Behalten'                   -> kein Umzug, Engine setzt
 *     Status 'Ausgeschlossen'
 * Pagination: Id-Cursor (ORDER BY Id, LIMIT 20) — bewusst zurückgelassene
 * Zeilen (Key+Offen) fallen hinter den Cursor und werden nicht erneut
 * gezogen. Bleibt eine Restliste (Chunk voll), enqueuet der Job den
 * nächsten Chunk (System.enqueueJob, Queueable→Queueable).
 *
 * Pro Zeile: Savepoint -> Abwesenheit des Ziel-Owners prüfen (EIN
 * Absence-SELECT je Chunk, Winner-Regel wie AbsenceSyncHandler):
 *   - anwesend            => Owner = Target_Owner__c, Status 'Verschoben'
 *   - abwesend + Deputy   => Owner = Stellvertreter, Status 'Stellvertretung'
 *   - abwesend + kein Deputy => Zeile 'Fehler' (D-6, retryable), Kunde bleibt
 *   - Exception           => Database.rollback(savepoint), Zeile 'Fehler'
 *
 * Geschrieben wird AUSSCHLIESSLICH OwnerId auf Account/Opportunity/Case/Task
 * (Haus 410/483: keine Status-/Frist-Felder — Construct-by-Construction);
 * abgeschlossene Arbeit wird nie geladen und bleibt beim Bearbeiter.
 * Zeilen-Updates als FRISCHE Teil-SObjects (Haus 459: ein update auf
 * gequeryten Instanzen schreibt auch ungewählte Felder).
 *
 * Governor (Design §5): Chunk 20 => 4 SELECT/Chunk + ≤ 4 DML-Statements/
 * Zeile × 20 = ≤ 80 DML je Chunk-Transaktion + Savepoints — unter dem
 * Limit 150 mit Margin (Limits zählen Versuche, Rollback setzt sie nicht
 * zurück). Die 10-Minuten-Grenze gilt pro Chunk-Transaktion, nicht über
 * die Kette; 3.000 Kunden = 150 gekettete Jobs, keine Plattform-Grenze.
 *
 * Letzter Chunk (Restliste leer): Plan-Stempel Executed_At__c;
 * 'Abgeschlossen' nur wenn keine Zeile in (Vorgesehen, Fehler) mehr steht;
 * dann RealignmentNotify (ADR-7/D-5: was tatsächlich bewegt wurde).
 *
 * FLS-Gate-Note (OpportunityForecastTrigger L22-31): Der 527-Trigger
 * enqueued den Recompute nur, wenn der agierende User FLS auf
 * Is_Committed__c hat — der Engine-Runner braucht SCRUM527_Forecast_Read
 * (Org-Schritt), sonst bleibt der Recompute ein stiller No-op (Konvergenz
 * über den Rebuilder-WebLink; Moves funktionieren trotzdem).
 *
 * @author developer-agent
 * @date 2026-12-20
 */
public without sharing class RealignmentExecutorJob implements Queueable {

    /** Deutscher Satz für D-6 (kein Stellvertreter) — House 483: Text(255). */
    public static final String ERR_KEIN_DEPUTY =
        'Zielverantwortlicher abwesend, kein Stellvertreter hinterlegt';

    /** Chunk-Größe (Design §5): ein Job = eine Transaktion = ≤ 80 DML. */
    public static final Integer CHUNK = 20;

    private final Id planId;
    /** null = erster Job der Kette; sonst Max-Id des vorherigen Chunks. */
    private final Id lastId;

    public RealignmentExecutorJob(Id planId) {
        this(planId, null);
    }

    public RealignmentExecutorJob(Id planId, Id lastId) {
        this.planId = planId;
        this.lastId = lastId;
    }

    /** Einstieg für Scheduler/Controller (Haus-Form CampaignRollupJob). */
    public static void enqueue(Id planId) {
        System.enqueueJob(new RealignmentExecutorJob(planId));
    }

    public void execute(QueueableContext ctx) {
        List<Realignment_Move__c> moveRows = queryChunk();
        if (moveRows.isEmpty()) {
            // Restliste leer: war der letzte Chunk voll, ist DIESER Job das
            // Kettenende — Plan-Stempel + Benachrichtigung gehören hierher.
            finishChain();
            return;
        }

        // Kind-Arbeit des Chunks VORAB gruppieren (keine SOQL im Loop).
        // Abgeschlossene Records werden nie geladen -> bleiben beim Bearbeiter.
        Set<Id> accountIds = new Set<Id>();
        Set<Id> targetOwners = new Set<Id>();
        for (Realignment_Move__c row : moveRows) {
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

        // Abwesenheit je Ziel-Owner: EIN SELECT je Chunk (SYSTEM_MODE —
        // das Absence-Schema gehört SCRUM-457/487, nicht diesem Ticket).
        Map<Id, RealignmentService.AbsenceState> absence =
            RealignmentService.loadAbsenceStates(targetOwners);

        List<Realignment_Move__c> rowUpdates = new List<Realignment_Move__c>();
        Id maxId = null;

        for (Realignment_Move__c row : moveRows) {
            maxId = row.Id; // ORDER BY Id => letzte Zeile = Max-Id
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

                // 2) Offene Opportunities des Chunks — je 1 Bulk-Update.
                List<Opportunity> opps = oppsByAccount.get(row.Account__c);
                if (opps != null && !opps.isEmpty()) {
                    List<Opportunity> fresh = new List<Opportunity>();
                    for (Opportunity o : opps) {
                        fresh.add(new Opportunity(Id = o.Id, OwnerId = finalOwner));
                    }
                    update fresh;
                }

                // 3) Offene Cases des Chunks (D-2: ziehen mit).
                List<Case> cases = casesByAccount.get(row.Account__c);
                if (cases != null && !cases.isEmpty()) {
                    List<Case> fresh = new List<Case>();
                    for (Case c : cases) {
                        fresh.add(new Case(Id = c.Id, OwnerId = finalOwner));
                    }
                    update fresh;
                }

                // 4) Offene Aufgaben des Chunks (WhatId = Kunde).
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
            + moveRows.size() + ' Zeilen verarbeitet, '
            + rowUpdates.size() + ' Statusgeschrieben');

        // ACHTUNG Haus-Falle (gemessen 2026-12-20, Probe 547): ein lokales
        // 'chunk' kollidiert mit der Konstante 'CHUNK' — der Compiler lost
        // beide Bezeichner gleich auf (Probe A: 'Illegal assignment from
        // List<Account> to Integer'; Proben B/C ohne lokales 'chunk': grün).
        // Lokale Variable heißt deshalb 'moveRows'.
        if (moveRows.size() == CHUNK) {
            // Mögliche Restliste — nächsten Chunk ketten (Cursor hinter
            // diesem Chunk; bewusst Zurückgelassenes fällt nicht erneut an).
            // Guard Haus 497 (Notify-Präzedenz, vom Architekten in R1
            // anerkannt): Gemessen (Sonde Run 707WU00001btP6l + Run
            // 707WU00001btJqD): Ein Enqueue AUS der Test-Tx klappt (Job
            // wird queued und im stopTest-Flush ausgefuehrt), aber der
            // geflushte Job darf selbst NICHT mehr enqueuen — async->async
            // wirft 'Maximum stack depth', un-gefangen IM FLUSH (T10 starb
            // genau daran: Drive enqueute Chunk 2, der Flush-Job processste
            // ihn voll und explodierte bei L256). Deshalb: Test-Kontext
            // ueberspringt den Ketten-Enqueue komplett; Tests treiben
            // jeden Chunk direkt (Haus-483-Muster). PROD-Pfad unverändert.
            if (!Test.isRunningTest()) {
                System.enqueueJob(new RealignmentExecutorJob(planId, maxId));
            } else {
                System.debug('SCRUM-547 EXEC plan ' + planId
                    + ': Test-Kontext — Ketten-Enqueue uebersprungen '
                    + '(Haus-497-Guard).');
            }
        } else {
            finishChain();
        }
    }

    private List<Realignment_Move__c> queryChunk() {
        String sql = 'SELECT Id, Account__c, Previous_Owner__c, Target_Owner__c, '
            + 'Status__c, Decision__c, Is_Key_Account__c '
            + 'FROM Realignment_Move__c '
            + 'WHERE Realignment__c = :planId AND Status__c = \'Vorgesehen\'';
        if (lastId != null) {
            sql += ' AND Id > :lastId';
        }
        sql += ' ORDER BY Id LIMIT ' + CHUNK;
        // Database.query liefert List<SObject> — KEIN impliziter Downcast
        // auf List<Realignment_Move__c> (Compile-Fehler gemessen
        // 2026-12-20, Dry-Run 0AfWU00000e5nsH0AQ). Expliziter Cast je Zeile.
        List<Realignment_Move__c> result = new List<Realignment_Move__c>();
        for (SObject so : Database.query(sql)) {
            result.add((Realignment_Move__c) so);
        }
        return result;
    }

    private void finishChain() {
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