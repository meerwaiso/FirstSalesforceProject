/**
 * SCRUM-565: Fallbesitzer-Info bei Loesung vor Ort (Design-Komponente 1,
 * after update: "Abgeschlossen + Geloest=true -> falls fuer den Fall kein
 * offener Einsatz (Geplant/In_Einsatz/Zur_Neuplanung) mehr existiert:
 * Fallbesitzer-Info per Queueable").
 *
 * House-Patterns:
 *  - Payload IM AUFRUFENDEN KONTEXT bauen, Versand im Queueable (Haus
 *    447/547, gemessen: ein Job, der seine Trigger-Records per SOQL
 *    re-readet, kann 0 Zeilen sehen). Der Job queryt NUR User/Case-fremde
 *    Daten NICHT - alles kommt im Payload mit.
 *  - Idempotenz Flag Fall_Besitzer_Informiert__c wird SYNCHRON per
 *    SYSTEM_MODE-Update gesetzt (Haus 509 RB-3/RB-4: Mechanismus-Schreib-
 *    pfad unabhaengig vom Object-Recht des Agierenden; das Flag ist fuer
 *    Business-Rollen read-only, E nur bei System-PS).
 *  - Offener-Einsatz-Check: nur informieren, wenn fuer den Fall kein
 *    Einsatz mit Status Geplant/In_Einsatz/Zur_Neuplanung mehr existsiert
 *    (D6-Spalte "Anfrage" blockiert die Information NICHT - ein neuer
 *    Antrag darf die Loesungsmeldung nicht aufhalten... der Wortlaut des
 *    Designs nennt genau diese drei Status).
 *
 * `without sharing`: der Handler liest fremde Cases/Einsaetze im
 * Mechanismus-Pfad (Quirks-Skill 564).
 */
public without sharing class EinsatzFallInfoService {

    /** Payload fuer den Versand-Queueable - gebaut im aufrufenden Kontext. */
    public class InfoPayload {
        @TestVisible public Id caseId;
        @TestVisible public String caseNumber;
        @TestVisible public String ownerEmail;
        @TestVisible public String ownerName;
        @TestVisible public String einsatzId;
        @TestVisible public String kundeName;
        @TestVisible public DateTime geloestAm;
    }

    /**
     * Faellt auf: nach dem Absetzen-Check wird das Idempotenz-Flag je
     * Einsatz gesetzt (SYSTEM_MODE) und der Versand-Queueable mit den
     * fertigen Payloads eingereiht.
     */
    public static void notifyCaseOwners(Set<Id> fallIds) {
        if (fallIds == null || fallIds.isEmpty()) { return; }

        // 1) Cases + Owner-Daten im aufrufenden Kontext laden (Haus 447:
        //    der Job darf diese Records nicht selbst re-queryen).
        Map<Id, Case> faelle = new Map<Id, Case>([
                SELECT Id, CaseNumber, OwnerId, Owner.Name, Owner.Email
                FROM Case WHERE Id IN :fallIds]);
        if (faelle.isEmpty()) { return; }

        // 2) Offene Einsaetze je Fall (D6-Statusmenge) - nur faelle ohne
        //    offenen Einsatz wird informiert.
        Map<Id, Integer> offenByFall = new Map<Id, Integer>();
        for (AggregateResult ar : [
                SELECT Fall__c, COUNT(Id) cn
                FROM Einsatz__c
                WHERE Fall__c IN :fallIds
                  AND Status__c IN ('Geplant', 'In_Einsatz', 'Zur_Neuplanung')
                GROUP BY Fall__c]) {
            offenByFall.put((Id) ar.get('Fall__c'), (Integer) ar.get('cn'));
        }
        Set<Id> zuInformieren = new Set<Id>();
        for (Id fallId : faelle.keySet()) {
            Integer offen = offenByFall.containsKey(fallId) ? offenByFall.get(fallId) : 0;
            if (offen == 0) { zuInformieren.add(fallId); }
        }
        if (zuInformieren.isEmpty()) { return; }

        // 3) Abgeschlossene+geloeste Einsaetze dieser Faelle finden (Payload-
        //   Quelle: welcher Einsatz wurde geloest?). Zeitstempel = Abgang-
        //    Zeitpunkt (closest an "geloest am"); kein eigenes Feld noetig.
        Map<Id, Einsatz__c> geloestByFall = new Map<Id, Einsatz__c>();
        for (Einsatz__c e : [
                SELECT Id, Fall__c, Kunde__r.Name, Abgang_Zeitpunkt__c,
                       LastModifiedDate
                FROM Einsatz__c
                WHERE Fall__c IN :zuInformieren
                  AND Status__c = 'Abgeschlossen'
                  AND Geloest__c = true
                ORDER BY LastModifiedDate DESC]) {
            if (!geloestByFall.containsKey(e.Fall__c)) {
                geloestByFall.put(e.Fall__c, e);
            }
        }

        // 4) Payloads bauen + Flag synchron setzen (SYSTEM_MODE).
        List<InfoPayload> payloads = new List<InfoPayload>();
        List<Einsatz__c> flaggen = new List<Einsatz__c>();
        for (Einsatz__c e : geloestByFall.values()) {
            Case c = faelle.get(e.Fall__c);
            if (c == null || c.Owner.Email == null) { continue; }
            InfoPayload p = new InfoPayload();
            p.caseId = c.Id;
            p.caseNumber = c.CaseNumber;
            p.ownerEmail = c.Owner.Email;
            p.ownerName = c.Owner.Name;
            p.einsatzId = e.Id;
            p.kundeName = (e.Kunde__r != null) ? e.Kunde__r.Name : null;
            p.geloestAm = (e.Abgang_Zeitpunkt__c != null)
                ? e.Abgang_Zeitpunkt__c : e.LastModifiedDate;
            payloads.add(p);
        }
        if (payloads.isEmpty()) { return; }

        // Flag-Setzung: alle Abgeschlossen+Geloest-Einsaetze der informierten
        // Faelle, deren Flag noch nicht gesetzt ist - SYSTEM_MODE wie Haus 509.
        for (Einsatz__c e : [
                SELECT Id, Fall_Besitzer_Informiert__c
                FROM Einsatz__c
                WHERE Fall__c IN :zuInformieren
                  AND Status__c = 'Abgeschlossen'
                  AND Geloest__c = true
                  AND Fall_Besitzer_Informiert__c = false]) {
            e.Fall_Besitzer_Informiert__c = true;
            flaggen.add(e);
        }
        if (!flaggen.isEmpty()) {
            try {
                EinsatzHandler.suppressPlanungGuards = true;
                Database.update(flaggen, false, System.AccessLevel.SYSTEM_MODE);
            } finally {
                EinsatzHandler.suppressPlanungGuards = false;
            }
        }

        if (!payloads.isEmpty()) {
            System.enqueueJob(new VersandQueueable(payloads));
        }
    }

    /**
     * Versand-Queueable (Haus 447/547): KEINE SOQL im Job - alle Daten
     * kommen aus dem im aufrufenden Kontext gebauten Payload.
     *getEmailInvocations()-Check, ≤10 Messages je sendEmail-Aufruf
     * (Haus-Shape RealignmentNotify).
     */
    public class VersandQueueable implements Queueable {
        private final List<InfoPayload> payloads;

        public VersandQueueable(List<InfoPayload> payloads) {
            this.payloads = payloads;
        }

        public void execute(QueueableContext context) {
            List<Messaging.SingleEmailMessage> mails =
                new List<Messaging.SingleEmailMessage>();
            for (InfoPayload p : payloads) {
                if (p.ownerEmail == null) { continue; }
                Messaging.SingleEmailMessage m = new Messaging.SingleEmailMessage();
                m.setToAddresses(new List<String>{p.ownerEmail});
                m.setSubject('SCRUM-565: Fall ' + p.caseNumber
                    + ' - Problem vor Ort geloest, Einsatz abgeschlossen');
                List<String> body = new List<String>();
                body.add('Hallo ' + (p.ownerName != null ? p.ownerName : '') + ',\n\n');
                body.add('der Technikerbesuch fuer Fall ' + p.caseNumber);
                if (p.kundeName != null) {
                    body.add(' (Kunde: ' + p.kundeName + ')');
                }
                body.add(' wurde vor Ort geloest und ist abgeschlossen.\n');
                if (p.geloestAm != null) {
                    body.add('Abgeschlossen am: '
                      + p.geloestAm.format('yyyy-MM-dd HH:mm') + '\n');
                }
                body.add('\nBitte pruefe den Fall und schliesse ihn - das System '
                  + 'schliesst Faelle nicht automatisch (SCRUM-565, D-Info).\n');
                // StringBuilder existiert in Apex NICHT (compile-gemessen
                // 25.12.2026 + Haus CustomerDuplicateService): String.join.
                m.setPlainTextBody(String.join(body, ''));
                mails.add(m);
            }
            if (mails.isEmpty()) { return; }
            Integer emailRest = Limits.getLimitEmailInvocations()
                - Limits.getEmailInvocations();
            if (emailRest <= 0) { return; }
            List<Messaging.SingleEmailMessage> capped = new List<Messaging.SingleEmailMessage>();
            Integer upper = Math.min(mails.size(), emailRest);
            for (Integer i = 0; i < upper; i++) { capped.add(mails.get(i)); }
            Messaging.sendEmail(capped);
        }
    }
}
