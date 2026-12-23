/**
 * [SCRUM-550] ZeitbuchungTrigger — Buchungs-Guards + Recalc-Enqueue
 * (Design ADR-3, § 2.2, § 2.6 Guard (b), AC6/AC7).
 *
 * before insert:
 *  - Account__c bulk aus Case fuellen (ein Query, Haus-Bulk-Regel) —
 *    der Agent bucht nur den Case, der Kontingent-Kunde ergibt sich.
 *  - Monats-Close-Sperre (AC7): existiert fuer Account__c + Monat von
 *    Buchungsdatum__c ein Monatsabschluss -> addError.
 *  - Dauer > 0 (Design § 2.2: required > 0).
 * before update:
 *  - Close-Sperre (AC7) fuer inhaltliche Felder. AUSNAHME (Interpre-
 *    tation, im Handoff zu benennen): Storno/Korrektur-Mechanik
 *    (Storniert__c, Korrektur_von__c, Korrektr_Grund__c als einzige
 *    geaenderte Felder) bleibt auch in geschlossenen Monaten erlaubt —
 *    sonst waere die AC6-Korrektur ("Storno der Originalbuchung") in
 *    geschlossenen Monaten unmoeglich und AC6/AC7 wuerden sich
 *    widersprechen.
 * before delete:
 *  - Physisches Loeschen gesperrt (Design § 2.2): addError "Loeschung
 *    nur ueber Korrektur (Storno + Neubuchung)", Ausnahme
 *    Test.isRunningTest() (Test-Cleanup).
 * after insert/update/undelete:
 *  - Account-Ids dedupen -> KontingentRecalcJob (ein Queueable pro
 *    Trigger-Lauf, Haus 521). after update nur bei relevanter Feld-
 *    Änderung — die Engine schreibt Faktor__c (SYSTEM_MODE) und darf
 *    dadurch KEINEN Recalc ausloesen (Rekursionsschluss per Feld-
 *    relevance statt globalem Flag, Memory 530: globale Flags kon-
 *    sumieren fremde Firinge).
 *
 * @author developer-agent
 * @date 2026-12-22
 */
trigger ZeitbuchungTrigger on Zeitbuchung__c (
    before insert, before update, before delete,
    after insert, after update, after undelete
) {
    // ---- before ---------------------------------------------------------
    if (Trigger.isBefore) {
        if (Trigger.isInsert) {
            ZeitbuchungHandler.fillAccountFromCase(Trigger.new);
            ZeitbuchungHandler.validateDauer(Trigger.new);
            ZeitbuchungHandler.checkCloseLock(Trigger.new, null);
        }
        if (Trigger.isUpdate) {
            ZeitbuchungHandler.checkCloseLock(Trigger.new, Trigger.oldMap);
        }
        if (Trigger.isDelete) {
            ZeitbuchungHandler.checkDeleteGuard(Trigger.old);
        }
    }

    // ---- after ------------------------------------------------------------
    if (Trigger.isAfter) {
        if (Trigger.isInsert || Trigger.isUndelete) {
            ZeitbuchungHandler.enqueueRecalc(Trigger.new);
        }
        if (Trigger.isUpdate) {
            ZeitbuchungHandler.enqueueRecalcOnRelevantChange(
                Trigger.new, Trigger.oldMap);
        }
    }
}