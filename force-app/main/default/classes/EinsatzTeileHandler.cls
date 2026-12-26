/**
 * [SCRUM-566] Handler für EinsatzTeileTrigger: Reservations-Auflösung bei
 * Absage/Abschluss und Umlagerungs-Hinweis bei Techniker-Wechsel (AK3).
 */
public without sharing class EinsatzTeileHandler {

    public static void nachUpdate(List<Einsatz__c> neue, Map<Id, Einsatz__c> oldMap) {
        Set<Id> stornieren = new Set<Id>();
        Set<Id> umbuchungen = new Set<Id>();
        Map<Id, Id> alterTechniker = new Map<Id, Id>();

        for (Einsatz__c e : neue) {
            Einsatz__c alt = oldMap.get(e.Id);
            if (alt == null) continue;
            if (alt.Status__c != 'Abgesagt' && e.Status__c == 'Abgesagt') {
                stornieren.add(e.Id);
            }
            if (alt.Status__c != 'Abgeschlossen' && e.Status__c == 'Abgeschlossen') {
                stornieren.add(e.Id);
            }
            if (alt.Techniker__c != e.Techniker__c && alt.Techniker__c != null) {
                umbuchungen.add(e.Id);
                alterTechniker.put(e.Id, alt.Techniker__c);
            }
        }

        // Absage/Abschluss: Aktiv-Reservierungen freeing (AK3).
        if (!stornieren.isEmpty()) {
            List<Reservierung__c> aktiv = [
                SELECT Id, Ersatzteil__c, Status__c FROM Reservierung__c
                WHERE Einsatz__c IN :stornieren AND Status__c = 'Aktiv'];
            if (!aktiv.isEmpty()) {
                for (Reservierung__c r : aktiv) r.Status__c = 'Storniert';
                update aktiv;
                Set<Id> teilIds = new Set<Id>();
                for (Reservierung__c r : aktiv) teilIds.add(r.Ersatzteil__c);
                ReservierungsService.recomputeReserviert(teilIds);
            }
        }

        // Umbuchung: Umlagerungs-Hinweis ans Lager (AK3).
        if (!umbuchungen.isEmpty()) {
            List<Einsatz__c> einsaetze = [SELECT Id, Name FROM Einsatz__c WHERE Id IN :umbuchungen];
            List<String> meldungen = new List<String>();
            for (Einsatz__c e : einsaetze) {
                List<String> zeilen = ReservierungsService.umlagerungshinweis(e.Id, alterTechniker.get(e.Id));
                if (!zeilen.isEmpty()) {
                    meldungen.add(ErsatzteilNotify.bodyUmlagerungshinweis(e.Name, zeilen));
                }
            }
            if (!meldungen.isEmpty()) {
                ErsatzteilNotify.sendToPs('SCRUM566_Lager',
                    '[SCRUM-566] Umlagerung nach Techniker-Wechsel', String.join(meldungen, '\n'));
            }
        }
    }
}
