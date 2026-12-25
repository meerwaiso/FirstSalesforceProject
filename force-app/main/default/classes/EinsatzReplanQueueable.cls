/**
 * SCRUM-565: Umbuchung bei Techniker-Ausfall (PO: "Wenn ein Techniker sich
 * krank meldet, muessen alle seine Einsaetze waehrend der Abwesenheit neu
 * geplant werden. Niemand muss sie suchen.").
 *
 * Design (Komponente 2): EinsatzAbsenceTrigger enqueuet NUR mit Daten aus
 * dem Trigger-Kontext; der Job (Async = Systemkontext, keine FLS-Abhaengigkeit
 * vom agierenden User, Haus 505) queryt Einsatz__c und setzt
 * Status__c=Zur_Neuplanung, Techniker__c=null, OwnerId=CreatedById.
 *
 * Haus 447 (gemessen, SCRUM-509/547): Ein Job, der seine TRIGGER-Records
 * per SOQL re-readet, kann 0 Zeilen sehen - deshalb rendert der Trigger die
 * Payload (UserId + Fenster) und der Job queryt nur Einsatz__c (fremdes
 * Objekt, kein 447-Risiko). Abweichung vom Design-Wortlaut "nur
 * Record-Ids": Payload traegt die Fenster direkt mit - gleiche Wirkung,
 * ein SOQL weniger im Job. Dokumentiert im Ticket.
 *
 * Idempotent: nur nicht-final (Geplant/In_Einsatz). suppressPlanungGuards
 * um das DML: System-Umbuchung braucht keinen Aenderungs_Grund und die
 * Planungs-Gates (a-d) duerfen den Mechanismus-Pfad nicht blockieren.
 */
public without sharing class EinsatzReplanQueueable implements Queueable {

    public class AbsencePayload {
        @TestVisible public Id userId;
        @TestVisible public Date von;
        @TestVisible public Date bis;
        public AbsencePayload(Id userId, Date von, Date bis) {
            this.userId = userId;
            this.von = von;
            this.bis = bis;
        }
    }

    private final List<AbsencePayload> payloads;

    public EinsatzReplanQueueable(List<AbsencePayload> payloads) {
        this.payloads = (payloads == null) ? new List<AbsencePayload>() : payloads;
    }

    public void execute(QueueableContext context) {
        if (payloads == null || payloads.isEmpty()) { return; }

        Set<Id> userIds = new Set<Id>();
        Date minVon = null; Date maxBis = null;
        for (AbsencePayload p : payloads) {
            if (p.userId == null || p.von == null) { continue; }
            userIds.add(p.userId);
            if (minVon == null || p.von < minVon) { minVon = p.von; }
            Date bis = (p.bis != null) ? p.bis : p.von;
            if (maxBis == null || bis > maxBis) { maxBis = bis; }
        }
        if (userIds.isEmpty() || minVon == null) { return; }

        // 1 SOQL: alle nicht-finalen Einsaetze der abwesenden Techniker im
        // Gesamtfenster; Feinfilter je Payload-Fenster in memory.
        List<Einsatz__c> kandidaten = [
                SELECT Id, Techniker__c, Start_Zeitpunkt__c, CreatedById, Status__c
                FROM Einsatz__c
                WHERE Techniker__c IN :userIds
                  AND Status__c IN ('Geplant', 'In_Einsatz')
                  AND Start_Zeitpunkt__c != null
                  AND Start_Zeitpunkt__c >= :DateTime.newInstance(minVon, Time.newInstance(0, 0, 0, 0))
                  AND Start_Zeitpunkt__c < :DateTime.newInstance(maxBis.addDays(1), Time.newInstance(0, 0, 0, 0))];
        if (kandidaten.isEmpty()) { return; }

        List<Einsatz__c> zuAendern = new List<Einsatz__c>();
        for (Einsatz__c e : kandidaten) {
            Date tag = EinsatzHandler.localDate(e.Start_Zeitpunkt__c);
            boolean imFenster = false;
            for (AbsencePayload p : payloads) {
                if (p.userId == e.Techniker__c && tag != null
                    && tag >= p.von && tag <= (p.bis != null ? p.bis : p.von)) {
                    imFenster = true;
                    break;
                }
            }
            if (!imFenster) { continue; }
            e.Status__c = EinsatzHandler.ST_NEUPLANUNG;
            e.Techniker__c = null;
            e.OwnerId = e.CreatedById;
            zuAendern.add(e);
        }
        if (zuAendern.isEmpty()) { return; }

        try {
            EinsatzHandler.suppressPlanungGuards = true;
            Database.update(zuAendern, false);
        } finally {
            EinsatzHandler.suppressPlanungGuards = false;
        }
    }
}
