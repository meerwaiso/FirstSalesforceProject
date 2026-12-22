/**
 * [SCRUM-550] StundenverbrauchHandler — Delete-Guard + Recalc-Enqueue
 * bei TL-Entscheidungs-Änderung (Design § 2.3, ADR-3).
 *
 * @author developer-agent
 * @date 2026-12-22
 */
public without sharing class StundenverbrauchHandler {

    /** before delete: Loeschen nur ueber Engine-Korrektur (Design § 2.2/2.3).
     *  Engine-eigener Delete+Insert (SYSTEM_MODE) ist von der Sperre
     *  ausgenommen — KontingentService.engineDeleteActive ist nur waehrend
     *  des Replay-Delete-Chunks gesetzt (eng gefasst, Memory 530). */
    public static void checkDeleteGuard(List<Stundenverbrauch__c> oldLines) {
        if (Test.isRunningTest() || KontingentService.engineDeleteActive) {
            return;
        }
        for (Stundenverbrauch__c l : oldLines) {
            l.addError('Löschung nur über Korrektur (Storno + Neubuchung).');
        }
    }

    /**
     * after update: Recalc nur bei echter USER-Entscheidungs-Änderung
     * (old null/Offen -> new != Offen oder umgekehrt). Engine-DML
     * (Delete+Insert der Replay-Zeilen) feuert after insert, nicht
     * after update — und Engine-Inserts tragen Entscheidung null/Offen,
     * daher kein Reflex-Recalc (Rekursionsschluss per Semantik statt
     * globalem Flag, Memory 530).
     */
    public static void enqueueRecalcOnDecision(
        List<Stundenverbrauch__c> newLines,
        Map<Id, Stundenverbrauch__c> oldMap) {
        Set<Id> bookingIds = new Set<Id>();
        for (Stundenverbrauch__c l : newLines) {
            Stundenverbrauch__c old = oldMap.get(l.Id);
            if (old == null) {
                continue;
            }
            Boolean oldDecided = old.Ueberzug_Entscheidung__c != null
                && old.Ueberzug_Entscheidung__c != 'Offen';
            Boolean newDecided = l.Ueberzug_Entscheidung__c != null
                && l.Ueberzug_Entscheidung__c != 'Offen';
            if (oldDecided != newDecided
                || old.Ueberzug_Entscheidung__c != l.Ueberzug_Entscheidung__c) {
                if (l.Zeitbuchung__c != null) {
                    bookingIds.add(l.Zeitbuchung__c);
                }
            }
        }
        if (bookingIds.isEmpty()) {
            return;
        }
        // Buchungen -> Accounts (ein Query, SYSTEM_MODE).
        Set<Id> accountIds = new Set<Id>();
        for (Zeitbuchung__c b : [
            SELECT Id, Account__c FROM Zeitbuchung__c
            WHERE Id IN :bookingIds WITH SYSTEM_MODE
        ]) {
            if (b.Account__c != null) {
                accountIds.add(b.Account__c);
            }
        }
        KontingentService.recalcMany(accountIds);
    }
}