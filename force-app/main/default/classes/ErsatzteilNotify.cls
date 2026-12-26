/**
 * [SCRUM-566] Benachrichtigungen fuer die Ersatzteilverwaltung (AK3/AK4/AK5/AK6/AK7).
 * Haus-Shape RealignmentNotify (SCRUM-547): buildMessage/Bodies SOQL-frei testbar,
 * Empfaenger = PS-Holder (Query PermissionSetAssignment, Join-Field PermissionSet.Name),
 * Chunking <= 10 Empfaenger / EIN sendEmail je Chunk, getEmailInvocations()-Check
 * vor Versand (kein Hard-Fail), im Test-Kontext synchron (Haus-Prezedenz 497/547:
 * eine Queueable-Tx darf im Test hoechstens EIN Further-Async enqueuen).
 *
 * @author developer-agent
 * @date 2026-12-26
 */
public without sharing class ErsatzteilNotify {

    public static final Integer RECIPIENTS_PER_CHUNK = 10;

    /** Empfaenger-Adressen je PS-Name (SOQL, einmal je Aufruf). */
    public static List<String> recipientsForPs(String psName) {
        List<String> out = new List<String>();
        for (PermissionSetAssignment a : [
                SELECT Assignee.Email
                FROM PermissionSetAssignment
                WHERE PermissionSet.Name = :psName
                  AND Assignee.Email != null]) {
            out.add(a.Assignee.Email);
        }
        return out;
    }

    /**
     * Reine Textbausteine (SOQL-frei, unit-testbar — Haus 547 buildMessage).
     */
    public static String bodyUnterdeckteReservierung(String einsatzName, List<String> fehlendeTeile) {
        return 'Einsatz ' + einsatzName + ' ist unterdeckt reserviert worden. Fehlende Teile: '
            + String.join(fehlendeTeile, ', ')
            + '. Der Einsatz bleibt planbar; das Lager sieht ihn in der Liste der Einsaetze mit fehlenden Teilen.';
    }

    public static String bodyUmlagerungshinweis(String einsatzName, List<String> zeilen) {
        return 'Einsatz ' + einsatzName + ' auf anderen Techniker umbucht. Im alten Van liegende Teile '
            + 'muessen umgelagert werden: ' + String.join(zeilen, '; ');
    }

    public static String bodyEinsatzVollstaendigBedient(String einsatzName) {
        return 'Einsatz ' + einsatzName + ' hat alle Teile — alle Reservierungen sind bedient.';
    }

    public static String bodyBestandsdifferenz(String teilNummer, Integer fehlbetrag, String technikerName) {
        return 'Bestandsdifferenz: Teil ' + teilNummer + ', ' + fehlbetrag
            + ' Stueck fehlten im Van von ' + technikerName + ' (Verbrauch konnte nicht vollstaendig '
            + 'gebucht werden). Bitte als Korrektur klären.';
    }

    public static String bodyWiederfehlschlag(String teilNummer, String geraetSerial, String einsatzName) {
        return 'Wiederfehlschlag: Teil ' + teilNummer + ' wurde innerhalb von 6 Monaten erneut an Gerät '
            + geraetSerial + ' verbaut (Einsatz ' + einsatzName + '). Moeglicherweise defektes Teil oder '
            + 'ungeklärte Ursache.';
    }

    public static String bodyRueckrufWarnung(String einsatzName, List<String> serials) {
        return 'Achtung: Offener Rueckruf fuer Geraet(e) ' + String.join(serials, ', ')
            + ' im Einsatz ' + einsatzName + '. Bitte Teilauswahl pruefen.';
    }

    public static String bodyMindestmenge(String teilNummer, Decimal freiMenge, Decimal mindestmenge) {
        return 'Mindestmenge unterschritten: Teil ' + teilNummer + ' — frei ' + freiMenge
            + ' unter Mindestmenge ' + mindestmenge + ' am Zentrallager.';
    }

    /**
     * Versand an alle Holder einer PS. Ein Chunk = eine E-Mail (bis 10 Empfaenger).
     * Gibt die Zahl versendeter E-Mails zurueck. Kein Hard-Fail bei Limits.
     */
    public static Integer sendToPs(String psName, String subject, String body) {
        List<String> recipients = recipientsForPs(psName);
        if (recipients.isEmpty()) {
            return 0;
        }
        // Haus 547: RESTKAPAZITAET pruefen (Limit - benutzt), nicht den Benutzzaehler.
        Integer emailRest = Limits.getLimitEmailInvocations()
            - Limits.getEmailInvocations();
        if (emailRest <= 0) {
            return 0; // Limit erschoepft -> Versand entfaellt, Traceability bleibt im Objekt
        }
        List<Messaging.SingleEmailMessage> mails = new List<Messaging.SingleEmailMessage>();
        // Apex hat KEIN List.subList (Haus 547): manueller Slice.
        for (Integer i = 0; i < recipients.size(); i += RECIPIENTS_PER_CHUNK) {
            List<String> chunk = new List<String>();
            for (Integer j = i; j < Math.min(i + RECIPIENTS_PER_CHUNK, recipients.size()); j++) {
                chunk.add(recipients[j]);
            }
            Messaging.SingleEmailMessage mail = new Messaging.SingleEmailMessage();
            mail.setToAddresses(chunk);
            mail.setSubject(subject);
            mail.setPlainTextBody(body);
            mails.add(mail);
        }
        Messaging.sendEmail(mails);
        return mails.size();
    }
}
