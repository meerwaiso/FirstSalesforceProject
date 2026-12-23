/**
 * [SCRUM-550] MonatsabschlussTrigger — Close-Vorgang (Design § 2.6,
 * ADR-3: "after insert: Snapshot via Queueable; before insert:
 * Duplikat-Guard").
 *
 * before insert:
 *  - Duplikat-Guard: ein Close je Account+Monat (Query, addError bei
 *    Duplikat — Single-Record-Konvention pro Account, Haus 516/521).
 *  - Monat wird auf den ERSTEN DES MONATS normalisiert (Design § 2.6:
 *    "immer Erster des Monats; Trigger normalisiert").
 * after insert:
 *  - Snapshot (Gekauft/Verbraucht/Verfallen/Ueberzug/Rest) via
 *    KontingentCloseJob (Queueable) — die Snapshot-Felder sind Engine-
 *    Space (SYSTEM_MODE), der Close-Vorgang selbst ist User-DML.
 *
 * Die SPERRE (AC7) auf Buchungen in geschlossenen Monaten sitzt im
 * ZeitbuchungTrigger/ZeitbuchungHandler.checkCloseLock (Query auf
 * Monatsabschluss) — nicht hier.
 *
 * @author developer-agent
 * @date 2026-12-22
 */
trigger MonatsabschlussTrigger on Monatsabschluss__c (
    before insert, after insert
) {
    if (Trigger.isBefore && Trigger.isInsert) {
        MonatsabschlussHandler.normalizeAndGuard(Trigger.new);
    }
    if (Trigger.isAfter && Trigger.isInsert) {
        MonatsabschlussHandler.enqueueSnapshot(Trigger.new);
    }
}