/**
 * SCRUM-504: Rollup-Trigger für Task — dünner Dispatcher (Haus-Muster 413).
 * Zählender Task = Subject IN ('Call','Email') + Status='Completed' +
 * WhatId/ActivityDate != null (Handler.countsTask). Change-Detection als
 * Superset (Design #2); der mustWrite-Guard im Handler schützt vor unnötigen
 * Writes. Ein Handler-Aufruf pro Trigger-Durchlauf (bulk-sicher).
 */
trigger AccountLastContactTaskTrigger on Task (after insert, after update, after delete) {
    Set<Id> affected = new Set<Id>();

    if (Trigger.isInsert) {
        for (Task t : Trigger.new) {
            if (AccountLastContactHandler.countsTask(t)) {
                affected.add(t.WhatId);
            }
        }
    } else if (Trigger.isDelete) {
        for (Task t : Trigger.old) {
            // Superset nach Design: Typ-Kandidat mit WhatId → Rebuild (Schutz,
            // falls die gelöschte Zeile doch der Winner war).
            if ((t.Subject == 'Call' || t.Subject == 'Email') && t.WhatId != null) {
                affected.add(t.WhatId);
            }
        }
    } else if (Trigger.isUpdate) {
        for (Integer i = 0; i < Trigger.new.size(); i++) {
            Task n = Trigger.new[i];
            Task o = Trigger.old[i];
            Boolean countedChanged =
                AccountLastContactHandler.countsTask(n) != AccountLastContactHandler.countsTask(o);
            Boolean relevantChanged = n.WhatId != o.WhatId || n.Subject != o.Subject
                || n.Status != o.Status || n.ActivityDate != o.ActivityDate
                || n.OwnerId != o.OwnerId;
            if (countedChanged || relevantChanged) {
                if (n.WhatId != null) {
                    affected.add(n.WhatId);
                }
                if (o.WhatId != null) {
                    affected.add(o.WhatId);
                }
            }
        }
    }

    if (!affected.isEmpty()) {
        AccountLastContactHandler.recompute(affected);
    }
}
