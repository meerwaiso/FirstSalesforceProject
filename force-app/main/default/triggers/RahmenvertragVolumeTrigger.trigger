/**
 * [SCRUM-562] Dünner Trigger auf Opportunity fuer den Volumen-Recalc
 * (Design ADR-4, Haus GroupRollupTrigger/521: relevante Felder
 * AccountId/Amount/CloseDate/StageName, ALT und NEU bei Wanderung).
 *
 * Die Enqueue-Logik liegt zentral in RahmenvertragVolumeEnqueuer —
 * keine SOQL, keine Validierung im Trigger-Kontext (521-Haus).
 */
trigger RahmenvertragVolumeTrigger on Opportunity (after insert, after update, after delete, after undelete) {
    if (Trigger.isAfter) {
        if (Trigger.isInsert) {
            Set<Id> ids = new Set<Id>();
            for (Opportunity o : Trigger.new) {
                if (o.AccountId != null) { ids.add(o.AccountId); }
            }
            RahmenvertragVolumeEnqueuer.fromOpportunityAccounts(ids);
        } else if (Trigger.isUpdate) {
            RahmenvertragVolumeEnqueuer.fromOpportunityUpdate(Trigger.new, Trigger.oldMap);
        } else if (Trigger.isDelete) {
            Set<Id> ids = new Set<Id>();
            for (Opportunity o : Trigger.old) {
                if (o.AccountId != null) { ids.add(o.AccountId); }
            }
            RahmenvertragVolumeEnqueuer.fromOpportunityAccounts(ids);
        } else if (Trigger.isUndelete) {
            Set<Id> ids = new Set<Id>();
            for (Opportunity o : Trigger.new) {
                if (o.AccountId != null) { ids.add(o.AccountId); }
            }
            RahmenvertragVolumeEnqueuer.fromOpportunityAccounts(ids);
        }
    }
}
