/**
 * [SCRUM-550] StundenverbrauchTrigger — TL-Entscheidungen loesen Recalc
 * aus (Design ADR-3: "bei Update der Entscheidung -> Queueable ->
 * recalcAccount"), physisches Loeschen ist gesperrt wie bei Buchungen
 * (§ 2.3: "Before-delete-Guard wie 2.2").
 *
 * Die Engine selbst schreibt Verbrauchszeilen per Delete+Insert
 * (SYSTEM_MODE) — dieser Trigger feuert dabei NICHT die Enqueue-Logik,
 * weil nur die Änderung von Ueberzug_Entscheidung__c durch einen
 * User einen Recalc ausloest (Engine-Zeilen tragen Entscheidung=Offen
 * oder null; ein Update wird nur gewertet, wenn old-Wert null/Offen
 * und new-Wert != Offen ist).
 *
 * @author developer-agent
 * @date 2026-12-22
 */
trigger StundenverbrauchTrigger on Stundenverbrauch__c (
    before update, before delete, after update
) {
    if (Trigger.isBefore && Trigger.isUpdate) {
        StundenverbrauchHandler.validateDecision(Trigger.new, Trigger.oldMap);
    }
    if (Trigger.isBefore && Trigger.isDelete) {
        StundenverbrauchHandler.checkDeleteGuard(Trigger.old);
    }
    if (Trigger.isAfter && Trigger.isUpdate) {
        StundenverbrauchHandler.enqueueRecalcOnDecision(
            Trigger.new, Trigger.oldMap);
    }
}