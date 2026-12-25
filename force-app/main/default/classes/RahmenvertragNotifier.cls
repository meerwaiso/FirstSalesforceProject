/**
 * [SCRUM-562] RahmenvertragNotifier — Benachrichtigungskanal fuer die
 * Warnbatches (Midpoint-Risiko, Erneuerungserinnerung).
 *
 * Haus-Shape SCRUM-553 DemoReservationNotifier: in-app = FeedItem auf dem
 * User-Feed, E-Mail = inline Messaging.SingleEmailMessage (kein
 * EmailTemplate-Verzeichnis im Repo), E-Mail-Limit-Check vor dem Versand
 * (Haus 428/537 — kein Hard-Fail, wenn das Limit erschoepft ist).
 * Empfaenger werden von den Batches gesammelt und hier je User
 * dedupliziert: ein Feed-Post und eine Mail pro Kollege, keine SOQL in
 * Schleifen.
 *
 * Query + Writes laufen in SYSTEM_MODE (Haus 521 ADR-3): der Nachtlauf
 * darf nicht von den FLS-Rechten des Triggerusers abhaengen.
 */
public without sharing class RahmenvertragNotifier {

    public class Notice {
        public Id userId;
        public String subject;
        public String body;
        public Notice(Id userId, String subject, String body) {
            this.userId = userId;
            this.subject = subject;
            this.body = body;
        }
    }

    /** Test seam (Haus 553): im Test-Kontext werden alle an send()
     *  uebergebenen Notices hier gesammelt, damit Batches "wer wurde
     *  benachrichtigt" asserten koennen. */
    @TestVisible public static List<Notice> sentInTest = new List<Notice>();

    public static void send(List<Notice> notices) {
        if (notices == null || notices.isEmpty()) {
            return;
        }
        if (Test.isRunningTest()) {
            sentInTest.addAll(notices);
        }
        Set<Id> userIds = new Set<Id>();
        for (Notice n : notices) {
            if (n.userId != null) {
                userIds.add(n.userId);
            }
        }
        if (userIds.isEmpty()) {
            return;
        }
        Map<Id, User> recipients = new Map<Id, User>();
        for (User u : [SELECT Id, Name, Email FROM User WHERE Id IN :userIds WITH SYSTEM_MODE]) {
            recipients.put(u.Id, u);
        }
        // One feed post per user, bundling all their notices.
        Map<Id, List<Notice>> byUser = new Map<Id, List<Notice>>();
        for (Notice n : notices) {
            if (n.userId == null || !recipients.containsKey(n.userId)) {
                continue;
            }
            if (!byUser.containsKey(n.userId)) {
                byUser.put(n.userId, new List<Notice>());
            }
            byUser.get(n.userId).add(n);
        }
        List<FeedItem> posts = new List<FeedItem>();
        for (Id userId : byUser.keySet()) {
            List<String> parts = new List<String>();
            for (Notice n : byUser.get(userId)) {
                parts.add(n.body);
            }
            FeedItem post = new FeedItem(ParentId = userId, Body = String.join(parts, '\n\n'));
            posts.add(post);
        }
        if (!posts.isEmpty()) {
            try {
                Database.insert(posts, false, AccessLevel.SYSTEM_MODE);
            } catch (Exception e) {
                System.debug('SCRUM-562 RahmenvertragNotifier: feed post failed: ' + e.getMessage());
            }
        }
        List<Messaging.SingleEmailMessage> mails = new List<Messaging.SingleEmailMessage>();
        for (Id userId : byUser.keySet()) {
            User u = recipients.get(userId);
            if (u.Email == null || u.Email.trim().length() == 0) {
                continue;
            }
            String name = (u.Name != null && u.Name.trim().length() > 0) ? u.Name.trim() : 'Kollege/Kollegin';
            List<String> subjects = new List<String>();
            List<String> bodies = new List<String>();
            for (Notice n : byUser.get(userId)) {
                subjects.add(n.subject);
                bodies.add(n.body);
            }
            Messaging.SingleEmailMessage m = buildMessage(u.Email, name,
                String.join(subjects, ' | '), String.join(bodies, '\n\n'));
            if (m != null) {
                mails.add(m);
            }
        }
        sendAll(mails);
    }

    /**
     * Rein, SOQL-frei (Haus CampaignOverBudgetNotifier.buildMessage): null
     * wenn der Empfaenger keine E-Mail-Adresse hat — dann bleibt nur der
     * Feed-Post.
     */
    public static Messaging.SingleEmailMessage buildMessage(
            String recipient, String recipientName, String subject, String body) {
        if (recipient == null || recipient.trim().length() == 0) {
            return null;
        }
        String name = (recipientName != null && recipientName.trim().length() > 0)
                ? recipientName.trim() : 'Kollege/Kollegin';
        Messaging.SingleEmailMessage message = new Messaging.SingleEmailMessage();
        message.setToAddresses(new List<String>{ recipient.trim() });
        message.setSubject(subject);
        message.setPlainTextBody('Guten Tag ' + name + ',\n\n' + body
            + '\n\nMit freundlichen Gruessen\nIhr Salesforce-System');
        return message;
    }

    /**
     * Versand mit E-Mail-Limit-Check vor dem Senden (Haus 428/537): wenn
     * das Limit erschoepft ist, wird nichts gesendet (kein Hard-Fail —
     * der Feed-Post ist das sichtbare Artefakt).
     */
    public static Integer sendAll(List<Messaging.SingleEmailMessage> messages) {
        if (messages == null || messages.isEmpty()) {
            return 0;
        }
        Integer emailRest = Limits.getLimitEmailInvocations() - Limits.getEmailInvocations();
        if (emailRest <= 0) {
            return 0;
        }
        List<Messaging.SingleEmailMessage> capped = new List<Messaging.SingleEmailMessage>();
        Integer upper = messages.size();
        if (emailRest < upper) {
            upper = emailRest;
        }
        for (Integer i = 0; i < upper; i++) {
            capped.add(messages.get(i));
        }
        Messaging.SendEmailResult[] res = Messaging.sendEmail(capped);
        Integer ok = 0;
        for (Messaging.SendEmailResult r : res) {
            if (r != null && r.isSuccess()) {
                ok++;
            }
        }
        return ok;
    }
}
