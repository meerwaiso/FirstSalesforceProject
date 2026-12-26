/**
 * [SCRUM-566] Trigger auf Lagerbestand__c.
 *
 * before insert/update:
 *  - Eindeutigkeit (Ersatzteil, Lagertyp, Techniker) — dreiteiliger Key, keine
 *    DB-Unique-Constraint möglich -> Bulk-Query + addError (Design).
 *  - Direkt-Edit-Guard: Menge__c darf nur per Lagerbewegung geaendert werden;
 *    System-Schreibpfade (LagerBestandService/VerbrauchService) setzen
 *    suppressDirectEditGuard.
 * after update (ZL-Zeilen): AK7 Mindestmeldung (Flag-Idempotenz + Reset).
 */
trigger LagerbestandTrigger on Lagerbestand__c (before insert, before update, after update) {
    if (Trigger.isBefore) {
        if (Trigger.isInsert) {
            LagerbestandHandler.checkEindeutigkeit(Trigger.new, null);
            LagerbestandHandler.checkMengeNullBeimAnlegen(Trigger.new);
        } else {
            LagerbestandHandler.checkEindeutigkeit(Trigger.new, Trigger.oldMap);
            LagerbestandHandler.checkDirectEditMenge(Trigger.new, Trigger.oldMap);
        }
    }
    if (Trigger.isAfter && Trigger.isUpdate) {
        LagerbestandHandler.checkMindestmeldungNachher(Trigger.new, Trigger.oldMap);
    }
}
