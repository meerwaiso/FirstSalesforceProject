/**
 * [SCRUM-566] Trigger auf Lagerbewegung__c — append-only (AK2).
 *
 * before update / before delete: addError — Bewegungen sind unveränderlich und
 * nicht löschbar; Fehler werden per Gegenbuchung korrigiert.
 * after insert: LagerBestandService.applyMovement (FOR UPDATE, never-below-zero),
 * Rollup Letzte_Bewegung__c, AK4-Allokierung bei Warenannahme am ZL, AK7-Check.
 * System-Schreibpfade (VerbrauchService) setzen systemWrite: die Menge ist dort
 * schon gesperrt/gebucht, die Bewegung ist nur Auditspur.
 */
trigger LagerbewegungTrigger on Lagerbewegung__c (before insert, before update, before delete, after insert) {
    if (Trigger.isBefore) {
        if (Trigger.isUpdate || Trigger.isDelete) {
            LagerbewegungHandler.blockiereUnverinderlich(Trigger.old);
        }
        if (Trigger.isInsert) {
            LagerbewegungHandler.checkPflichtfelder(Trigger.new);
        }
    }
    if (Trigger.isAfter && Trigger.isInsert) {
        LagerbewegungHandler.nachInsert(Trigger.new);
    }
}
