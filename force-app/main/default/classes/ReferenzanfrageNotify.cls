/**
 * [SCRUM-555] ReferenzanfrageNotify — Queueable fuer Referenz-Benachrichtigungen
 * (ADR-8: E-Mail via Messaging.SingleEmailMessage, Haus 550 — kein
 * EmailTemplate-Verzeichnis im Repo; Pfad-Ziel = User, daher KEINE Owner-Email
 * noetig). Payload im Job (Haus 447: keine SOQL im Job).
 *
 * Kein try/catch (Haus 445/447-Befund): ein fehlschlagender Job traegt den
 * Fehler im AsyncApexJob — das swallowte Catch war genau die Ursache, warum
 * SCRUM-447 44 Jobs &quot;Completed/0 Errors&quot; ohne Effekt zeigte.
 */
public with sharing class ReferenzanfrageNotify implements Queueable {
    private final List<ReferenzanfrageService.MailPayload> payloads;

    public ReferenzanfrageNotify(List<ReferenzanfrageService.MailPayload> payloads) {
        this.payloads = payloads;
    }

    public void execute(QueueableContext ctx) {
        sendAll(payloads);
    }

    /** Versand — extrahiert, damit Tests den Pfad ohne Async-Kontext abdecken
     *  (QueueableContext nicht konstruierbar, gemessen 2026-10-12). */
    @testVisible
    public static void sendAll(List<ReferenzanfrageService.MailPayload> payloads) {
        if (payloads == null || payloads.isEmpty()) { return; }
        List<Messaging.SingleEmailMessage> mails = new List<Messaging.SingleEmailMessage>();
        for (ReferenzanfrageService.MailPayload p : payloads) {
            if (p.userId == null) { continue; }
            Messaging.SingleEmailMessage m = new Messaging.SingleEmailMessage();
            m.setTargetObjectId(p.userId);
            m.setSubject(p.subject);
            m.setPlainTextBody(p.body);
            m.setSaveAsActivity(false);
            mails.add(m);
        }
        if (!mails.isEmpty()) {
            ReferenzanfrageNotify.sentCount += mails.size();
            Messaging.sendEmail(mails);
        }
    }

    @testVisible private static Integer sentCount = 0;
}