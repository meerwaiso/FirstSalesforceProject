/**
 * SCRUM-565: Trigger auf Absence__c -enqueue des Replan-Jobs bei Ausfall.
 *
 * House-Pattern AbsenceSyncTrigger (SCRUM-457): "after save" ist kein Apex-
 * Event-Token; Events explizit listen. Eine Trigger-Datei pro Objekt -
 * AbsenceSyncTrigger existiert bereits fuer das Mirror; der Replan-Trigger ist
 * ein ZWEITER Trigger auf demselben Objekt (Design: "EinsatzAbsenceTrigger"),
 * da die Mirror-Logik (SCRUM-457) nicht angefasst werden darf.
 *
 * after insert/update: neue/verlaengerte Abwesenheit -> alle geplanten/laufenden
 * Einsaetze des abwesenden Users im Fenster muessen umbucht werden (PO: "Niemand
 * muss sie suchen... der Disponent sieht sie sofort in einer Liste").
 *
 * Haus 447 (gemessen): Der Job darf die Absence-Records NICHT selbst re-queryen
 * (0-Zeilen-Befund) - der Trigger rendert die payload (UserId, Fenster) im
 * Kontext, wo die Records schon in Hand sind, und der Job queryt nur Einsatz__c.
 */
trigger EinsatzAbsenceTrigger on Absence__c (after insert, after update) {
    List<EinsatzReplanQueueable.AbsencePayload> payloads =
        new List<EinsatzReplanQueueable.AbsencePayload>();
    for (Absence__c a : Trigger.new) {
        if (a.Absent_User__c == null || a.Start__c == null) { continue; }
        // Nur relevante Fenster: nicht schon vorbei (End__c >= heute oder leer
        // = offen; Haus 457: Ende inclusively).
        if (a.End__c != null && a.End__c < Date.today()) { continue; }
        payloads.add(new EinsatzReplanQueueable.AbsencePayload(
            a.Absent_User__c, a.Start__c,
            a.End__c != null ? a.End__c : Date.today()));
    }
    if (!payloads.isEmpty()) {
        System.enqueueJob(new EinsatzReplanQueueable(payloads));
    }
}
