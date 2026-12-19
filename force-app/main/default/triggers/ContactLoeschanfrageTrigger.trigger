/**
 * [SCRUM-544] Trigger für den DSGVO-Löschprozess am Contact.
 * Dünner Wrapper um ContactLoeschanfrageHandler (Haus-Muster: Logik im
 * Handler, Trigger = Event-Weitergabe). Siehe Handler-Javadoc für den
 * Zustandsautomat und die FLS-Hinweise.
 *
 * after insert/update — kein before-Block: der Handler schreibt nur
 * Steuerfelder und das Consent-Feld (SCRUM-531), die Zeit-Wächte liegen
 * als Validierungsregeln vor der DML.
 *
 * @author developer-agent
 * @date 2026-12-19
 */
trigger ContactLoeschanfrageTrigger on Contact (after insert, after update) {
    ContactLoeschanfrageHandler.handleAfter(
        Trigger.new,
        Trigger.isUpdate ? Trigger.oldMap : null);
}