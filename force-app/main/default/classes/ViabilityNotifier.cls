/**
 * [SCRUM-577] Benachrichtigung an den Programm-Verantwortlichen bei
 * unterbesetztem Termin (AC1: "benachrichtigt das System den
 * Verantwortlichen des Schulungsprogramms, der den Termin halten oder
 * absagen kann").
 *
 * Haus-Pattern SCRUM-553/575 (BookingPromotionNotifier/
 * DemoReservationNotifier), 1:1-Form: FeedItem + inline Mail,
 * @TestVisible sentInTest-Seam, SYSTEM_MODE, Dedup pro User.
 *
 * Empfaenger: die aufgeloeste ProgramOwnerPerson
 * (Course__r.Program_Owner__c ?? Course__r.OwnerId). Inaktiv/leer ->
 * Log-only (Ruling-3-Muster, kein Fallback auf Kontoeigentuemer - der
 * Termin hat keinen Kundenbezug).
 */
public without sharing class ViabilityNotifier {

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

    /** Test-Seam (Haus 553/537): im Test-Kontext gesammelte Notices. */
    @TestVisible public static List<Notice> sentInTest = new List<Notice>();

    /**
     * @param dateId       der unterbesetzte Termin
     * @param ownerId      aufgeloeste Owner-Person (Program_Owner__c ?? OwnerId)
     * @param dateLabel    Termin Datum (iso)
     * @param bookedCount  aktuelle Booked-Zahl
     * @param minCount     Mindestteilnehmerzahl
     */
    public static void notifyUnderstaffed(Id dateId, Id ownerId, String dateLabel,
                                          Integer bookedCount, Integer minCount) {
        // Kein clear() hier: der Batch ruft pro Termin auf (553-Muster -
        // Test-Helfer cleared vor dem Lauf, s. DemoReservationNoShowTest).
        if (ownerId == null) {
            System.debug('SCRUM-577 ViabilityNotifier: date ' + dateId
                + ' understaffed (' + bookedCount + '/' + minCount
                + ') but no program owner resolvable - logged, not delivered.');
            return;
        }
        Map<Id, User> users = new Map<Id, User>();
        for (User u : [
                SELECT Id, Name, Email, IsActive
                FROM User WHERE Id IN :new Set<Id>{ ownerId } WITH SYSTEM_MODE]) {
            users.put(u.Id, u);
        }
        User owner = users.get(ownerId);
        if (owner == null || !owner.IsActive) {
            System.debug('SCRUM-577 ViabilityNotifier: program owner ' + ownerId
                + ' inactive/missing for date ' + dateId + ' - logged, not delivered.');
            return;
        }
        String subject = 'SCRUM-577: Termin unterbesetzt - Entscheidung halten/absagen';
        String body = 'SCRUM-577: Der Kurstermin ' + (dateLabel != null ? dateLabel : 'unbekannt')
            + ' hat nur ' + bookedCount + ' von mindestens ' + minCount
            + ' Teilnehmern (Prueffenster zwei Wochen vorher). Bitte entscheiden:'
            + ' Termin halten (Decision Held) oder absagen (Decision Cancelled)'
            + ' - bei Absage bucht das System alle Buchungen automatisch um.';
        Notice n = new Notice(owner.Id, subject, body);
        sentInTest.add(n);
        send(new List<Notice>{ n });
    }

    public static void send(List<Notice> notices) {
        if (notices == null || notices.isEmpty()) {
            return;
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
                System.debug('SCRUM-577 ViabilityNotifier: feed post failed: ' + e.getMessage());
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
            String subject = String.join(subjects, ' | ');
            if (subject.length() > 180) {
                subject = subject.substring(0, 177) + '...';
            }
            Messaging.SingleEmailMessage m = BookingPromotionNotifier.buildMessage(
                u.Email, name, subject, String.join(bodies, '\n\n'));
            if (m != null) {
                mails.add(m);
            }
        }
        RebookingNotifier.sendAll(mails);
    }
}
