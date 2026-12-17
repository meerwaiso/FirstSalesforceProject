/**
 * [SCRUM-537] Vollrecompute der Campaign-ROI-Rollup-Felder
 * (Leads_Sourced__c, Converted_Leads__c, Won_Revenue__c).
 *
 * without sharing / System-Kontext (ADR-4): der async Job schreibt Felder,
 * die Sales-Reps nicht sehen duerfen — synchroner Trigger-DML liesse im
 * FLS-Kontext des acting Users laufen (Haus 459/505), der async Job nicht.
 *
 * Mechanik folgt OpenOpportunityRollupHandler (SCRUM-416): GROUP-BY-Voll-
 * recompute, 1 SELECT + 2 GROUP-BY-SOQL + 1 update pro Aufruf, unabhaengig
 * von der Kampagnenzahl (kein SOQL in Loop), Write nur bei tatsaechlicher
 * Aenderung, idempotent, heilt Umhaengen und Drift selbst. Fehlende Zeilen
 * zaehlen als 0.
 *
 * Attribution (ADR-3/ADR-5):
 *   Leads_Sourced__c   — alle Leads mit Campaign__c = Kampagne
 *   Converted_Leads__c — davon IsConverted = true
 *   Won_Revenue__c     — SUM(Amount) der Opportunities mit CampaignId =
 *                        Kampagne UND IsWon = true; verlorene Deals zaehlen NICHT.
 *
 * Won_Revenue__c ist Currency(18,0), Opportunity.Amount Currency(18,2)
 * (beides gemessen 2026-12-17): Summen werden vor Vergleich/Schreib auf
 * Scale 0 gerundet, damit gespeicherter und berechneter Wert identisch
 * bleiben und das Write-nur-bei-Aenderung-Gate stabil ist.
 *
 * @author developer-agent
 * @date 2026-12-17
 */
public without sharing class CampaignRollupService {

    public static void recalculate(Set<Id> campaignIds) {
        if (campaignIds == null || campaignIds.isEmpty()) {
            return;
        }

        Map<Id, Campaign> current = new Map<Id, Campaign>(
            [SELECT Id, Leads_Sourced__c, Converted_Leads__c, Won_Revenue__c
             FROM Campaign WHERE Id IN :campaignIds]);

        // Leads: Gesamt und konvertiert in EINER GROUP-BY-Query.
        Map<Id, Integer> leadsById = new Map<Id, Integer>();
        Map<Id, Integer> convertedById = new Map<Id, Integer>();
        for (AggregateResult r : [
                SELECT Campaign__c cid, IsConverted conv, COUNT(Id) cnt
                FROM Lead
                WHERE Campaign__c IN :campaignIds
                GROUP BY Campaign__c, IsConverted]) {
            Id campId = (Id) r.get('cid');
            Integer cnt = (Integer) r.get('cnt');
            Boolean conv = (Boolean) r.get('conv');
            leadsById.put(campId,
                leadsById.containsKey(campId) ? leadsById.get(campId) + cnt : cnt);
            if (conv) {
                convertedById.put(campId,
                    convertedById.containsKey(campId)
                        ? convertedById.get(campId) + cnt : cnt);
            }
        }

        // Deals: nur won zaehlt als Revenue (IsWon = true), lost bei 0.
        Map<Id, Decimal> wonRevenueById = new Map<Id, Decimal>();
        for (AggregateResult r : [
                SELECT CampaignId cid, IsWon won, SUM(Amount) amt
                FROM Opportunity
                WHERE CampaignId IN :campaignIds
                GROUP BY CampaignId, IsWon]) {
            if (!(Boolean) r.get('won')) {
                continue;
            }
            Id campId = (Id) r.get('cid');
            Decimal amt = r.get('amt') == null ? 0 : (Decimal) r.get('amt');
            wonRevenueById.put(campId,
                wonRevenueById.containsKey(campId)
                    ? wonRevenueById.get(campId) + amt : amt);
        }

        List<Campaign> toUpdate = new List<Campaign>();
        for (Id campId : campaignIds) {
            Campaign c = current.get(campId);
            if (c == null) {
                continue; // Kampagne geloescht zwischen Enqueue und Job — nichts zu tun
            }
            Integer newLeads =
                leadsById.containsKey(campId) ? leadsById.get(campId) : 0;
            Integer newConverted =
                convertedById.containsKey(campId) ? convertedById.get(campId) : 0;
            Decimal newWon = wonRevenueById.containsKey(campId)
                ? wonRevenueById.get(campId).setScale(0) : 0;

            Integer curLeads =
                c.Leads_Sourced__c == null ? 0 : c.Leads_Sourced__c.intValue();
            Integer curConverted =
                c.Converted_Leads__c == null ? 0 : c.Converted_Leads__c.intValue();
            Decimal curWon = c.Won_Revenue__c == null ? 0 : c.Won_Revenue__c;

            if (curLeads != newLeads || curConverted != newConverted
                    || curWon != newWon) {
                c.Leads_Sourced__c = newLeads;
                c.Converted_Leads__c = newConverted;
                c.Won_Revenue__c = newWon;
                toUpdate.add(c);
            }
        }
        if (!toUpdate.isEmpty()) {
            update toUpdate;
        }
    }
}
