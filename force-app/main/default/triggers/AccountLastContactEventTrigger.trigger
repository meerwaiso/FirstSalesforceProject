/**
 * SCRUM-504: Rollup-Trigger für Event — dünner Dispatcher (Haus-Muster 413).
 * Vorbedingung contributes(e) = WhatId + ActivityDate gesetzt (Design #3); die
 * Ende-Regel (EndDateTime <= now || All-Day ab ActivityDate) prüft der Handler.
 * Update tracked zusätzlich EndDateTime; der zeitbasierte Übergang „Termin endet"
 * wird vom Nachtlauf (3 Uhr) gefangen (ADR-4), der Trigger deckt nachträgliche
 * Änderungen ab. Ein Handler-Aufruf pro Trigger-Durchlauf (bulk-sicher).
 */
trigger AccountLastContactEventTrigger on Event (after insert, after update, after delete) {
    Set<Id> affected = new Set<Id>();

    if (Trigger.isInsert) {
        for (Event e : Trigger.new) {
            if (AccountLastContactHandler.contributes(e)) {
                affected.add(e.WhatId);
            }
        }
    } else if (Trigger.isDelete) {
        for (Event e : Trigger.old) {
            if (AccountLastContactHandler.contributes(e)) {
                affected.add(e.WhatId);
            }
        }
    } else if (Trigger.isUpdate) {
        for (Integer i = 0; i < Trigger.new.size(); i++) {
            Event n = Trigger.new[i];
            Event o = Trigger.old[i];
            Boolean countedChanged =
                AccountLastContactHandler.contributes(n) != AccountLastContactHandler.contributes(o);
            Boolean relevantChanged = n.WhatId != o.WhatId || n.ActivityDate != o.ActivityDate
                || n.EndDateTime != o.EndDateTime || n.OwnerId != o.OwnerId;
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
