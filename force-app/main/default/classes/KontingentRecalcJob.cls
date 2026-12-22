/**
 * [SCRUM-550] KontingentRecalcJob — async Recalc-Queueable (Design ADR-3,
 * Haus-Muster GroupRollupJob/SCRUM-521).
 *
 * WHY ASYNC: Trigger-Transaktionen (Buchungen, Blocks, Entscheidungen)
 * bleiben schlank — sie validieren und reihen nur ein. Das schwere
 * Voll-Replay (Ahnenkette, Blöcke, Buchungen, Feiertage, DML-Chunks)
 * läuft hier, ohne agierenden User, alle Schreibpfade SYSTEM_MODE
 * (ADR-1), damit service-verwaltete Felder auch für User ohne Edit-FLS
 * schreibbar sind.
 *
 * Payload chunked at KontingentService.JOB_CHUNK (2000 Ids); größere
 * Mengen ketten in Folge-Jobs (Haus 521). Rekursion ist per Konstruktion
 * ausgeschlossen: die Engine schreibt nur Stundenverbrauch/Block-Rest/
 * Account-Summen — keiner dieser Pfade enqueued erneut (Zeitbuchung-
 * Trigger feuert nur auf Zeitbuchung-DML, die Engine macht keine).
 *
 * @author developer-agent
 * @date 2026-12-22
 */
public without sharing class KontingentRecalcJob implements Queueable {

    private final List<Id> accountIds;

    /** Produktions-Konstruktor: Standard-Chunk. */
    public KontingentRecalcJob(List<Id> accountIds) {
        this.accountIds = accountIds == null
            ? new List<Id>()
            : accountIds;
    }

    /**
     * Enqueued den Recalc für die angegebenen Accounts, chunked at
     * KontingentService.JOB_CHUNK — ein Job pro Chunk.
     */
    public static void enqueue(Set<Id> accountIds) {
        if (accountIds == null || accountIds.isEmpty()) {
            return;
        }
        List<Id> ids = new List<Id>(accountIds);
        Integer chunk = KontingentService.JOB_CHUNK;
        for (Integer i = 0; i < ids.size(); i += chunk) {
            Integer endIdx = Math.min(i + chunk, ids.size());
            List<Id> part = new List<Id>();
            for (Integer j = i; j < endIdx; j++) {
                part.add(ids.get(j));
            }
            System.enqueueJob(new KontingentRecalcJob(part));
        }
    }

    public void execute(QueueableContext context) {
        for (Id accountId : accountIds) {
            KontingentService.recalcAccount(accountId);
        }
    }
}