/**
 * [SCRUM-555] ReferenzanfrageTrigger — Lebenszyklus der Anfrage.
 * before insert: Guards G1–G6 (Service, addError).
 * after insert:  Share fuer Kontoinhaber + Schaltwinkel &quot;nie angefragt&quot;
 *                + Notify-Queueable an den Owner (Entscheidungsbedarf).
 * before update: Entscheidungs-Guard (nur Kontoinhaber; Ablehnung mit
 *                Begruendung; Decision_By/Date in Trigger.new) und
 *                Protokoll-Guard (nur Request-Owner, nur bei Zugesagt;
 *                Account-Writeback Zaehler/letzte Nutzung).
 * after update:  AC5-Mail an den anfragenden Rep (Zusage/Ablehnung).
 * Enforcement liegt DAMIT im Trigger — UI-Edit und Service.decide()
 * laufen durch denselben Pfad (einziger Enforcement-Punkt, Design).
 */
trigger ReferenzanfrageTrigger on Referenzanfrage__c (before insert, before update, after insert, after update) {
    if (Trigger.isBefore && Trigger.isInsert) {
        ReferenzanfrageHandler.beforeInsert(Trigger.new);
    }
    if (Trigger.isAfter && Trigger.isInsert) {
        ReferenzanfrageHandler.afterInsert(Trigger.new);
    }
    if (Trigger.isBefore && Trigger.isUpdate) {
        ReferenzanfrageHandler.beforeUpdate(Trigger.oldMap, Trigger.newMap);
    }
    if (Trigger.isAfter && Trigger.isUpdate) {
        ReferenzanfrageHandler.afterUpdate(Trigger.oldMap, Trigger.newMap);
    }
}