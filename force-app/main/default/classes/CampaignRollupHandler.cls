/**
 * [SCRUM-537] Trigger-seitiger Sammler fuer den Campaign-ROI-Rollup (ADR-4).
 *
 * Trigger schreiben KEINE Campaign-Felder: synchroner Trigger-DML liefe im
 * FLS-Kontext des acting Users (Haus-Lektion 459/505) — Sales-Reps editieren
 * Deals, duerfen die ROI-/Rollup-Felder aber nicht sehen oder schreiben.
 * Statt dessen sammelt jeder Trigger-Kontext die deduplizierten Kampagnen-Ids
 * und reiht GEN EINEN async Job ein (CampaignRollupJob ->
 * CampaignRollupService.recalculate), der im System-Kontext laeuft.
 * Struktur folgt OpenOpportunityRollupHandler (SCRUM-416) — GROUP-BY-Voll-
 * recompute, Write-nur-bei-Aenderung, idempotent, heilt Umhaengen selbst —
 * mit dem einen bewussten Unterschied: async statt synchron (ADR-4).
 *
 * Update-Relevanz: ALTER und NEUER Kampagnen-Id, wenn das relevante Feld
 * sich geaendert hat (Umhaengen heilt beide Kampagnen, Haus 416).
 * Kein statischer Guard (Haus-Lektion 530): der Rollup-Service schreibt nur
 * Rollup-Felder, sein Campaign-Update läuft ueber den Relevanz-Filter der
 * Over-Budget-Trigger-Kette ohnehin nicht erneut hier into.
 *
 * @author developer-agent
 * @date 2026-12-17
 */
public with sharing class CampaignRollupHandler {

    // ---- Lead ---------------------------------------------------------------

    public static void onLeadInsert(List<Lead> newLeads) {
        Set<Id> ids = new Set<Id>();
        for (Lead l : newLeads) {
            if (l.Campaign__c != null) {
                ids.add(l.Campaign__c);
            }
        }
        enqueue(ids);
    }

    // update: nur wenn Campaign__c (Umhaengen) oder IsConverted (Konvertierung)
    // geaendert — dann alte UND neue Kampagne.
    public static void onLeadUpdate(List<Lead> newLeads, Map<Id, Lead> oldMap) {
        Set<Id> ids = new Set<Id>();
        for (Lead l : newLeads) {
            Lead old = oldMap.get(l.Id);
            if (old == null) {
                continue;
            }
            if (old.Campaign__c != l.Campaign__c || old.IsConverted != l.IsConverted) {
                if (l.Campaign__c != null) {
                    ids.add(l.Campaign__c);
                }
                if (old.Campaign__c != null) {
                    ids.add(old.Campaign__c);
                }
            }
        }
        enqueue(ids);
    }

    public static void onLeadDelete(List<Lead> oldLeads) {
        Set<Id> ids = new Set<Id>();
        for (Lead l : oldLeads) {
            if (l.Campaign__c != null) {
                ids.add(l.Campaign__c);
            }
        }
        enqueue(ids);
    }

    public static void onLeadUndelete(List<Lead> revived) {
        onLeadInsert(revived);
    }

    // ---- Opportunity ----------------------------------------------------------

    public static void onOpportunityInsert(List<Opportunity> newOpps) {
        Set<Id> ids = new Set<Id>();
        for (Opportunity o : newOpps) {
            if (o.CampaignId != null) {
                ids.add(o.CampaignId);
            }
        }
        enqueue(ids);
    }

    // update: nur wenn CampaignId (Umhaengen), IsWon (won/lost) oder Amount
    // (Umwertung) geaendert — dann alte UND neue Kampagne.
    public static void onOpportunityUpdate(List<Opportunity> newOpps,
                                           Map<Id, Opportunity> oldMap) {
        Set<Id> ids = new Set<Id>();
        for (Opportunity o : newOpps) {
            Opportunity old = oldMap.get(o.Id);
            if (old == null) {
                continue;
            }
            if (old.CampaignId != o.CampaignId
                    || old.IsWon != o.IsWon
                    || old.Amount != o.Amount) {
                if (o.CampaignId != null) {
                    ids.add(o.CampaignId);
                }
                if (old.CampaignId != null) {
                    ids.add(old.CampaignId);
                }
            }
        }
        enqueue(ids);
    }

    public static void onOpportunityDelete(List<Opportunity> oldOpps) {
        Set<Id> ids = new Set<Id>();
        for (Opportunity o : oldOpps) {
            if (o.CampaignId != null) {
                ids.add(o.CampaignId);
            }
        }
        enqueue(ids);
    }

    public static void onOpportunityUndelete(List<Opportunity> revived) {
        onOpportunityInsert(revived);
    }

    private static void enqueue(Set<Id> campaignIds) {
        if (!campaignIds.isEmpty()) {
            CampaignRollupJob.enqueue(campaignIds);
        }
    }
}
