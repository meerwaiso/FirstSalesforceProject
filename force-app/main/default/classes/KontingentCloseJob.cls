/**
 * [SCRUM-550] KontingentCloseJob — Queueable fuer den Monatsabschluss-
 * Snapshot (Design § 2.6: "after insert: Snapshot via Queueable").
 *
 * Der Close-Vorgang ist User-DML (TL/Innendienst legen den Record an);
 * die Snapshot-Berechnung laeuft async im Systemkontext (SYSTEM_MODE),
 * damit die Engine-Space-Felder fuer jeden User schreibbar bleiben.
 * Ein Job fuer alle Closings eines Trigger-Laufes (bulk-safe: Query
 * pro Closing, Snapshot-Fenster sind klein).
 *
 * @author developer-agent
 * @date 2026-12-22
 */
public without sharing class KontingentCloseJob implements Queueable {

    private final List<Id> closingIds;

    public KontingentCloseJob(List<Id> closingIds) {
        this.closingIds = closingIds == null
            ? new List<Id>()
            : closingIds;
    }

    public void execute(QueueableContext context) {
        if (closingIds.isEmpty()) {
            return;
        }
        for (Monatsabschluss__c c : [
            SELECT Id, Account__c, Monat__c
            FROM Monatsabschluss__c
            WHERE Id IN :closingIds
            WITH SYSTEM_MODE
        ]) {
            MonatsabschlussHandler.snapshot(c);
        }
    }
}