/**
 * SCRUM-553 AC7/AC8: the notification channel for reservation events.
 *
 * House shape: in-app = FeedItem on the recipient's user feed (Haus
 * OpportunityOverdueNotification), email = inline Messaging.SingleEmailMessage
 * (Haus CampaignOverBudgetNotifier — no EmailTemplate directory in this repo),
 * email-limit check before sending (Haus 428/537 — no hard fail when the
 * limit is spent). Recipients are collected in bulk by the batches and
 * deduplicated per user here: one feed post and one email per colleague, no
 * SOQL in loops.
 *
 * Query + writes run in SYSTEM_MODE (house SCRUM-521 ADR-3): the nightly path
 * must not depend on the FLS/object rights of whoever triggered it.
 *
 * @author developer-agent
 * @date 2026-12-23
 */
public without sharing class DemoReservationNotifier {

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

    /** Test seam: im Test-Kontext werden alle an send() uebergebenen Notices
     *  hier gesammelt, damit Batches "wer wurde benachrichtigt" asserten
     *  koennen — E-Mail-Zeilen sind in der Test-Org nicht verifizierbar
     *  (Haus 537), der Feed-Post kann unter runAsfehlgeschlagen sein. */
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
            StringBuilder bundle = new StringBuilder();
            for (Notice n : byUser.get(userId)) {
                if (bundle.length() > 0) {
                    bundle.append('\n\n');
                }
                bundle.append(n.body);
            }
            FeedItem post = new FeedItem(ParentId = userId, Body = bundle.toString());
            posts.add(post);
        }
        if (!posts.isEmpty()) {
            try {
                Database.insert(posts, false, AccessLevel.SYSTEM_MODE);
            } catch (Exception e) {
                System.debug('SCRUM-553 DemoReservationNotifier: feed post failed: ' + e.getMessage());
            }
        }
        List<Messaging.SingleEmailMessage> mails = new List<Messaging.SingleEmailMessage>();
        for (Id userId : byUser.keySet()) {
            User u = recipients.get(userId);
            if (u.Email == null || u.Email.trim().length() == 0) {
                continue;
            }
            String name = (u.Name != null && u.Name.trim().length() > 0) ? u.Name.trim() : 'Kollege/Kollegin';
            StringBuilder subject = new StringBuilder();
            StringBuilder body = new StringBuilder();
            for (Notice n : byUser.get(userId)) {
                if (subject.length() > 0) {
                    subject.append(' | ');
                }
                subject.append(n.subject);
                if (body.length() > 0) {
                    body.append('\n\n');
                }
                body.append(n.body);
            }
            Messaging.SingleEmailMessage m = buildMessage(u.Email, name, subject.toString(), body.toString());
            if (m != null) {
                mails.add(m);
            }
        }
        sendAll(mails);
    }

    /**
     * Rein, SOQL-frei (Haus CampaignOverBudgetNotifier.buildMessage): null when
     * the recipient has no email address — then only the feed post remains.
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
            + '\n\nMit freundlichen Grüßen\nIhr Salesforce-System');
        return message;
    }

    /**
     * Versand mit E-Mail-Limit-Check vor dem Senden (Haus 428/537): wenn das
     * Limit erschoepft ist, wird nichts gesendet (kein Hard-Fail — der
     * Feed-Post ist das sichtbare Artefakt und liegt ready).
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
