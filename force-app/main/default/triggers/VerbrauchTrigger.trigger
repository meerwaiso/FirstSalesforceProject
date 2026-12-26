/**
 * [SCRUM-566] Trigger auf Verbrauch__c (AK5/AK6/AK8).
 * before insert: Van-Grenze — Techniker-Only-User darf nur fuer eigene Einsätze
 *   verbrauchen (Anwendungslogik, kein Sharing).
 * after insert: VerbrauchService.book() — Verbrauch vom Van-Bestand, Clamp
 *   (nie unter null), Bestandsdifferenz bei Fehlbetrag, Zahlungspflichtig-Snapshot.
 * after insert: Wiederfehlschlag-Check (6 Monate, gleiches Geraet) -> Serviceleitung.
 */
trigger VerbrauchTrigger on Verbrauch__c (before insert, after insert) {
    if (Trigger.isBefore && Trigger.isInsert) {
        VerbrauchHandler.vorInsert(Trigger.new);
    }
    if (Trigger.isAfter && Trigger.isInsert) {
        VerbrauchHandler.nachInsert(Trigger.new);
    }
}
