/**
 * [SCRUM-527] ForecastRecalcBatch — async Re-Compute nach Opportunity-Events
 * (Design: Database.Batchable, 200er-Chunks, vom Trigger ge enqueued).
 *
 * Scope = betroffene User (QueryLocator ueber ihre Ids); der Payload traegt
 * die betroffenen (User, Quartal)-Paare mit. Der Service rechnet bewusst ALLE
 * 8 Scope-Quartale je User neu (Notizen #3): CloseDate-Verschiebung (altes +
 * neues Quartal) und Owner-Wechsel fallen damit automatisch richtig aus —
 * kein vergessbares Paar.
 *
 * Rekursion ausgeschlossen per Konstruktion: der Batch schreibt nur
 * Forecast-Objekte, nie Opportunities (Design-Governor-Abschnitt).
 *
 * @author developer-agent
 * @date 2026-12-11
 */
public without sharing class ForecastRecalcBatch
        implements Database.Batchable<SObject> {

    private final Map<Id, Set<String>> pairsByUser;

    public ForecastRecalcBatch(Map<Id, Set<String>> pairsByUser) {
        this.pairsByUser = pairsByUser == null
                ? new Map<Id, Set<String>>()
                : pairsByUser;
    }

    /** Enqueued den Re-Compute fuer die betroffenen User, 200er-Chunks. */
    public static void enqueue(Map<Id, Set<String>> pairsByUser) {
        if (pairsByUser == null || pairsByUser.isEmpty()) {
            return;
        }
        List<Id> userIds = new List<Id>(pairsByUser.keySet());
        Integer chunk = ForecastRecalcService.CHUNK;
        for (Integer i = 0; i < userIds.size(); i += chunk) {
            Integer endIdx = Math.min(i + chunk, userIds.size());
            Map<Id, Set<String>> part = new Map<Id, Set<String>>();
            for (Integer j = i; j < endIdx; j++) {
                part.put(userIds.get(j), pairsByUser.get(userIds.get(j)));
            }
            Database.executeBatch(new ForecastRecalcBatch(part), chunk);
        }
    }

    public Database.QueryLocator start(Database.BatchableContext ctx) {
        // House-Muster (GroupRollupNightlyBatch / DecisionMakerBackfillBatch):
        // bind-freier QueryLocator + SYSTEM_MODE. Collection-Binds in
        // dynamischen Strings werfen in Testklassen mit User-Kontextwechsel
        // tmpVar1 (SCRUM-487/488 — List-Konvertierung hilft dort nicht);
        // das Filtering passiert in execute().
        return Database.getQueryLocator(
                'SELECT Id FROM User', AccessLevel.SYSTEM_MODE);
    }

    public void execute(Database.BatchableContext ctx, List<SObject> scope) {
        Set<Id> affected = new Set<Id>();
        for (SObject so : scope) {
            User u = (User) so;
            if (pairsByUser.containsKey(u.Id)) {
                affected.add(u.Id);
            }
        }
        if (affected.isEmpty()) {
            return;
        }
        ForecastRecalcService.recompute(affected);
    }

    public void finish(Database.BatchableContext ctx) {
        // Kein eigenes Run-Log-Objekt (Design: scope-haltend) — Status ist in
        // Setup > Apex Jobs sichtbar (house-Befund SCRUM-367).
    }
}