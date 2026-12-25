/**
 * [SCRUM-562] RahmenvertragVolumeEnqueuer — trigger-seitige Enqueue-Logik
 * (Haus 521 GroupRollupEnqueuer: eine Definition von "was enqueued einen
 * Recalc", kein Drift zwischen Trigger-Dateien).
 *
 * Opportunity-Events (RahmenvertragVolumeTrigger):
 *  - insert/delete/undelete: AccountId != null → enqueue AccountId
 *  - update: AccountId, Amount, CloseDate oder StageName geändert →
 *            ALT und NEU AccountId (Deal wandert zwischen Konten;
 *            StageName steuert IsWon, Amount/CloseDate die Summe bzw.
 *            die Term-Zugehörigkeit)
 *
 * Vertragsseitige Events (ADR-4: "reihen direkt Recalc-Jobs ein"):
 *  - Vertrag Kunde__c-Änderung: ALT und NEU Kunde
 *  - Vertrag Zugesagtes_Volumen_EUR__c-Änderung: NEU Kunde (Basis ändert
 *    sich → Marker-Reset erfolgt im Vertrag-Handler, hier nur Recalc)
 *  - Stufe/Ausnahme Anlage/Änderung/Löschung: Kunde des Vertrags
 *
 * Dedup: ein Set je Trigger-Kontext, EIN enqueue-Aufruf (Job chunkt
 * selbst auf JOB_CHUNK).
 */
public with sharing class RahmenvertragVolumeEnqueuer {

    /** Opportunity-Insert/Deletion/Undeletion. */
    public static void fromOpportunityAccounts(Set<Id> accountIds) {
        enqueue(accountIds);
    }

    /** Opportunity-Update: relevante Felder → ALT und NEU. */
    public static void fromOpportunityUpdate(List<Opportunity> newOpps,
                                             Map<Id, Opportunity> oldMap) {
        Set<Id> ids = new Set<Id>();
        for (Opportunity o : newOpps) {
            Opportunity old = oldMap.get(o.Id);
            if (old == null) { continue; }
            Boolean relevant = old.AccountId != o.AccountId
                || old.Amount != o.Amount
                || old.CloseDate != o.CloseDate
                || old.StageName != o.StageName;
            if (!relevant) { continue; }
            if (o.AccountId != null) { ids.add(o.AccountId); }
            if (old.AccountId != null) { ids.add(old.AccountId); }
        }
        enqueue(ids);
    }

    /** Vertrag-Update: Kunde-Änderung → ALT und NEU; Zusage-Änderung → NEU. */
    public static void fromContractUpdate(List<Rahmenvertrag__c> newRecs,
                                          Map<Id, Rahmenvertrag__c> oldMap) {
        Set<Id> ids = new Set<Id>();
        for (Rahmenvertrag__c v : newRecs) {
            Rahmenvertrag__c old = oldMap.get(v.Id);
            if (old == null) { continue; }
            if (old.Kunde__c != v.Kunde__c) {
                if (v.Kunde__c != null) { ids.add(v.Kunde__c); }
                if (old.Kunde__c != null) { ids.add(old.Kunde__c); }
            } else if (old.Zugesagtes_Volumen_EUR__c != v.Zugesagtes_Volumen_EUR__c) {
                if (v.Kunde__c != null) { ids.add(v.Kunde__c); }
            }
        }
        enqueue(ids);
    }

    /** Stufe/Ausnahme/Vertrag-Insert: Kunde des Vertrags. */
    public static void fromContractInsert(List<Rahmenvertrag__c> newRecs) {
        Set<Id> ids = new Set<Id>();
        for (Rahmenvertrag__c v : newRecs) {
            if (v.Kunde__c != null) { ids.add(v.Kunde__c); }
        }
        enqueue(ids);
    }

    /** Stufe/Ausnahme-Delete oder -Update: Kunde des (Parent-)Vertrags. */
    public static void fromChildAccounts(Map<Id, Id> contractIdToKunde) {
        Set<Id> ids = new Set<Id>();
        for (Id kunde : contractIdToKunde.values()) {
            if (kunde != null) { ids.add(kunde); }
        }
        enqueue(ids);
    }

    private static void enqueue(Set<Id> accountIds) {
        if (accountIds == null || accountIds.isEmpty()) { return; }
        RahmenvertragVolumeRecalcJob.enqueue(accountIds);
    }
}
