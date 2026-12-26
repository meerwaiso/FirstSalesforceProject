/**
 * [SCRUM-566] Zweiter Trigger auf Einsatz__c (HausCase hat 12 Trigger je Objekt —
 * mehrere Trigger pro Objekt sind Haus-Pattern). Diese Datei gehört zu SCRUM-566
 * und reagiert NUR auf Status-/Techniker-Wechsel mit Reservations-Auswirkung:
 *
 * after update Status -> Abgesagt: alle Aktiv-Reservierungen -> Storniert (AK3).
 * after update Status -> Abgeschlossen: restliche Aktiv-Reservierungen -> Storniert
 *   ('Unbenutztes wird frei', AK3/AK5).
 * after update Techniker__c-Wechsel: Umlagerungs-Hinweis ans Lager für Teile, die
 *   im Van des BISSHARIGEN Technikers liegen (AK3).
 */
trigger EinsatzTeileTrigger on Einsatz__c (after update) {
    EinsatzTeileHandler.nachUpdate(Trigger.new, Trigger.oldMap);
}
