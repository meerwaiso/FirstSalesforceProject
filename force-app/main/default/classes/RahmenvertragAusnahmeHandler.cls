/**
 * [SCRUM-562] RahmenvertragAusnahmeHandler — Trigger-Orchestrierung auf
 * Rahmenvertrag_Ausnahme__c (Design ADR-3/ADR-9).
 *
 * before insert/update/delete:
 *  - Parent-Lock (ADR-9): Ausnahme eines abgelaufenden Vertrags gesperrt.
 *  - Recalc-Enqueue (ADR-4): Deckung ändert sich → Kunde des Vertrags.
 *    (Design nennt insert/update/delete; die Design-Triggerzeile laedt
 *    "Vor update/delete" — ein Insert AENDERT die Deckung ebenfalls und
 *    muss recalcen; dokumentierte Abweichung, siehe Jira-Handoff.)
 *  - Keine Historie: Ausnahmen sind keine getrackten Bedingungen (ADR-7
 *    listet nur Zusage/Termine/Stufen-Zeilen).
 */
public without sharing class RahmenvertragAusnahmeHandler {

    public static void handleBeforeInsert(List<Rahmenvertrag_Ausnahme__c> newRecs) {
        handle(newRecs);
    }

    public static void handleBeforeUpdate(List<Rahmenvertrag_Ausnahme__c> newRecs) {
        handle(newRecs);
    }

    public static void handleBeforeDelete(List<Rahmenvertrag_Ausnahme__c> oldRecs) {
        handle(oldRecs);
    }

    private static void handle(List<Rahmenvertrag_Ausnahme__c> recs) {
        Set<Id> contractIds = new Set<Id>();
        for (Rahmenvertrag_Ausnahme__c x : recs) {
            if (x.Vertrag__c != null) { contractIds.add(x.Vertrag__c); }
            if (x.Account__c == null) {
                x.addError('SCRUM-562: Der ausgeschlossene Konto ist Pflicht.');
            }
        }
        if (contractIds.isEmpty()) { return; }
        List<Id> idList = new List<Id>(contractIds);
        Map<Id, Rahmenvertrag__c> parents = new Map<Id, Rahmenvertrag__c>(
            [SELECT Id, Ende_Datum__c, Kunde__c FROM Rahmenvertrag__c WHERE Id IN :idList]);
        for (Rahmenvertrag_Ausnahme__c x : recs) {
            Rahmenvertrag__c p = parents.get(x.Vertrag__c);
            if (p != null && p.Ende_Datum__c != null && p.Ende_Datum__c < System.today()) {
                x.addError('SCRUM-562: The parent framework agreement has expired ('
                    + p.Ende_Datum__c.format() + ') and is locked — its exceptions cannot be changed.');
            }
        }
        Map<Id, Id> contractToKunde = new Map<Id, Id>();
        for (Rahmenvertrag__c v : parents.values()) {
            contractToKunde.put(v.Id, v.Kunde__c);
        }
        RahmenvertragVolumeEnqueuer.fromChildAccounts(contractToKunde);
    }
}
