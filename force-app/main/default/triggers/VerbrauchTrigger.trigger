/**
 * [SCRUM-566] Trigger auf Verbrauch__c (AK5/AK6/AK8).
 * after insert: VerbrauchService.book() — Verbrauch vom Van-Bestand, Clamp
 * (nie unter null), Bestandsdifferenz bei Fehlbetrag, Zahlungspflichtig-Snapshot.
 * after insert: Wiederfehlschlag-Check (6 Monate, gleiches Geraet) -> Serviceleitung.
 */
trigger VerbrauchTrigger on Verbrauch__c (after insert) {
    VerbrauchHandler.nachInsert(Trigger.new);
}
