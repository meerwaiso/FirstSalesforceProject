/**
 * [SCRUM-580] Notifier-Shape 1:1 Haus-ViabilityNotifier (gemessen):
 * FeedItem-Bundle (Database.insert, allOrNone=false, SYSTEM_MODE) plus
 * Messaging.SingleEmailMessage-Liste. Der Batch baut die Notices pro
 * Gruppe (Empfaenger-Aufloesung im Chunk, keine SOQL in Schleifen) und
 * ruft send() EINMAL in finish() auf ("ein Versand am Ende", Design).
 *
 * Empfaenger (AC4 woertlich): der AKTUELLE Kontoeigentuermer
 * (Account(Contact.AccountId).OwnerId). Ohne/Inaktiv -> Log-only
 * (577-Empfaenger-Ketten-Muster, kein Fallback).
 *
 * @author developer-agent
 * @date 2027-01-01
 */
public without sharing class QualificationExpirationNotifier {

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

    /** Test-Seam (Haus 553/537/577): im Test-Kontext gesammelte Notices. */
    @TestVisible public static List<Notice> sentInTest = new List<Notice>();

    public static String subjectFor() {
        return 'SCRUM-580: Qualifikation laeuft ab - Refresher anbieten';
    }

    public static String bodyFor(String personName, String courseTitle,
                                 String models, String expiresOn) {
        return 'SCRUM-580: Die Qualifikation von '
            + (personName != null ? personName : 'unbekannt')
            + ' fuer ' + (courseTitle != null ? courseTitle : 'unbekannten Kurs')
            + ' (Modell(e): ' + (models != null ? models : 'unbekannt') + ')'
            + ' laeuft am ' + (expiresOn != null ? expiresOn : 'unbekannt')
            + ' ab. Bitte rechtzeitig einen Refresher anbieten.';
    }

    public static void send(List<Notice> notices) {
        if (notices == null || notices.isEmpty()) {
            return;
        }
        sentInTest.addAll(notices);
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
        for (User u : [SELECT Id, Name, Email FROM User
                      WHERE Id IN :userIds WITH SYSTEM_MODE]) {
            recipients.put(u.Id, u);
        }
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
            FeedItem post = new FeedItem(ParentId = userId,
                                         Body = String.join(parts, '\n\n'));
            posts.add(post);
        }
        if (!posts.isEmpty()) {
            try {
                Database.insert(posts, false, AccessLevel.SYSTEM_MODE);
            } catch (Exception e) {
                System.debug('SCRUM-580 ExpirationNotifier: feed post '
                    + 'failed: ' + e.getMessage());
            }
        }
        List<Messaging.SingleEmailMessage> mails =
            new List<Messaging.SingleEmailMessage>();
        for (Id userId : byUser.keySet()) {
            User u = recipients.get(userId);
            if (u.Email == null || u.Email.trim().length() == 0) {
                continue;
            }
            String name = (u.Name != null && u.Name.trim().length() > 0)
                ? u.Name.trim() : 'Kollege/Kollegin';
            List<String> subjects = new List<String>();
            List<String> bodies = new List<String>();
            for (Notice n : byUser.get(userId)) {
                subjects.add(n.subject);
                bodies.add(n.body);
            }
            String subject = String.join(subjects, ' | ');
            if (subject.length() > 180) {
                subject = subject.substring(0, 177) + '...';
            }
            Messaging.SingleEmailMessage m = BookingPromotionNotifier.buildMessage(u.Email, name, subject, String.join(bodies, '\n\n'));
            if (m != null) {
                mails.add(m);
            }
        }
        RebookingNotifier.sendAll(mails);
    }
}
