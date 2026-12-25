/**
 * [SCRUM-562] RahmenvertragVolumeRecalcJob — async Recalc-Queueable
 * (Design ADR-4, Haus 521 GroupRollupJob).
 *
 * WHY ASYNC: der Import-Trigger-Kontext (tausende Chancen) bleibt schlank —
 * er validiert und enqueued nur. Die schwere Baum-/Aggregat-Arbeit läuft
 * hier, ohne den agierenden User (SYSTEM_MODE im Service).
 *
 * Payload auf RahmenvertragVolumeService.JOB_CHUNK gechunkt; größere Sets
 * ketten in Folge-Jobs. Rekursion ausgeschlossen per Konstruktion: der
 * Service schreibt nur Systemfelder des Vertrags, der Vertrag-Trigger
 * enqueued nur bei Bedingung-Änderungen (Asynch-Kontext = eigene
 * Transaktion, kein Re-Entry).
 */
public without sharing class RahmenvertragVolumeRecalcJob implements Queueable {

    private final List<Id> accountIds;

    public RahmenvertragVolumeRecalcJob(List<Id> accountIds) {
        this.accountIds = accountIds == null ? new List<Id>() : accountIds;
    }

    /** Enqueue in Chunks von RahmenvertragVolumeService.JOB_CHUNK. */
    public static void enqueue(Set<Id> accountIds) {
        if (accountIds == null || accountIds.isEmpty()) { return; }
        List<Id> ids = new List<Id>(accountIds);
        Integer chunk = RahmenvertragVolumeService.JOB_CHUNK;
        for (Integer i = 0; i < ids.size(); i += chunk) {
            Integer endIdx = Math.min(i + chunk, ids.size());
            // Apex-List hat KEIN sublist() (Compiler, 24.12.) — manueller Chunk
            List<Id> part = new List<Id>();
            for (Integer j = i; j < endIdx; j++) { part.add(ids.get(j)); }
            System.enqueueJob(new RahmenvertragVolumeRecalcJob(part));
        }
    }

    public void execute(QueueableContext context) {
        RahmenvertragVolumeService.recalc(new Set<Id>(accountIds));
    }
}
