/**
 * [SCRUM-577] Benachrichtigung nach viability-Absage (AC4: "jeder
 * urspruengliche Bucher erfaehrt, was mit seinen Leuten passiert ist").
 *
 * Haus-Pattern SCRUM-553/575 (BookingPromotionNotifier), 1:1-Form:
 *  - in-app = FeedItem auf dem User-Feed des Empfaengers,
 *  - E-Mail = inline Messaging.SingleEmailMessage (kein EmailTemplate-
 *    Verzeichnis im Repo), Limit-Check vor Versand (kein Hard-Fail),
 *  - Empfaenger bulk-sammelt und pro User dedupliziert,
 *  - Queries/Writes in SYSTEM_MODE (Haus 521 ADR-3),
 *  - @TestVisible sentInTest-Seam (Haus 537).
 *
 * Empfaenger (PO-Ruling 3, Kommentar 25217, Carry-over 25235): die
 * Person, die die (urspruengliche) Buchung angelegt hat =
 * Booking__c.CreatedById. Fallback-Kette: inaktiver/fehlender Bucher
 * -> Konteigentuemer (Account.OwnerId via Contact); weder Bucher noch
 * Konteigentuemer -> geloggt, nicht zugestellt.
 */
public without sharing class RebookingNotifier {

    public class Outcome {
        public Id oldBookingId;
        public Id bookerUserId;    // CreatedById der alten Buchung
        public Id contactId;       // Contact__c der alten Buchung (Fallback)
        public Boolean rebooked;   // true = auf neuen Termin umgebucht
        public String newDateLabel; // Zieltermin (iso) bei rebooked
        public Outcome(Id oldBookingId, Id bookerUserId, Id contactId,
                       Boolean rebooked, String newDateLabel) {
            this.oldBookingId = oldBookingId;
            this.bookerUserId = bookerUserId;
            this.contactId = contactId;
            this.rebooked = rebooked;
            this.newDateLabel = newDateLabel;
        }
    }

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

    public static void notifyRebookings(List<Outcome> outcomes) {
        if (outcomes == null || outcomes.isEmpty()) {
            return;
        }
        sentInTest.clear();

        // Q1: Bucher-Users (Aktiv-Check fuer die Fallback-Kette).
        Set<Id> bookerIds = new Set<Id>();
        for (Outcome o : outcomes) {
            if (o.bookerUserId != null) {
                bookerIds.add(o.bookerUserId);
            }
        }
        Map<Id, User> bookers = new Map<Id, User>();
        if (!bookerIds.isEmpty()) {
            for (User u : [
                    SELECT Id, Name, Email, IsActive
                    FROM User WHERE Id IN :bookerIds WITH SYSTEM_MODE]) {
                bookers.put(u.Id, u);
            }
        }

        // Fallback noetig? (Bucher fehlt oder ist inaktiv)
        Set<Id> fallbackContactIds = new Set<Id>();
        for (Outcome o : outcomes) {
            User booker = o.bookerUserId == null ? null : bookers.get(o.bookerUserId);
            if ((booker == null || !booker.IsActive) && o.contactId != null) {
                fallbackContactIds.add(o.contactId);
            }
        }
        // Q2 (nur bei Fallback): Contact -> Account.OwnerId in EINER
        // Query; Q3 (nur bei Fallback): Owner-User-Aktivitaet/adresse.
        Map<Id, Id> ownerByContact = new Map<Id, Id>();
        Map<Id, User> ownerUsers = new Map<Id, User>();
        if (!fallbackContactIds.isEmpty()) {
            for (Contact c : [
                    SELECT Id, Account.OwnerId
                    FROM Contact WHERE Id IN :fallbackContactIds
                    WITH SYSTEM_MODE]) {
                if (c.AccountId != null && c.Account.OwnerId != null) {
                    ownerByContact.put(c.Id, c.Account.OwnerId);
                }
            }
            Set<Id> ownerIds = new Set<Id>(ownerByContact.values());
            if (!ownerIds.isEmpty()) {
                for (User u : [
                        SELECT Id, Name, Email, IsActive
                        FROM User WHERE Id IN :ownerIds WITH SYSTEM_MODE]) {
                    ownerUsers.put(u.Id, u);
                }
            }
        }

        // Notices bauen: pro Outcome ein Empfaenger (Fallback-Kette),
        // Dedup pro User erfolgt in send().
        List<Notice> notices = new List<Notice>();
        for (Outcome o : outcomes) {
            String body;
            String subject;
            if (o.rebooked) {
                subject = 'SCRUM-577: Kurstermin abgesagt - Umbuchung erfolgt';
                body = 'SCRUM-577: Der Kurstermin fuer Ihre Buchung ' + o.oldBookingId
                    + ' wurde vom Trainingsprogramm abgesagt. Ihre Buchung wurde'
                    + ' automatisch auf den naechsten freien Termin umgebucht'
                    + (o.newDateLabel != null ? ' (' + o.newDateLabel + ')' : '')
                    + '. Sie behalten Ihren Platz in der urspruenglichen Reihenfolge.';
            } else {
                subject = 'SCRUM-577: Kurstermin abgesagt - kein Ersatztermin';
                body = 'SCRUM-577: Der Kurstermin fuer Ihre Buchung ' + o.oldBookingId
                    + ' wurde vom Trainingsprogramm abgesagt. Aktuell gibt es keinen'
                    + ' freien Ersatztermin fuer diesen Kurs - das System hat keinen'
                    + ' Ersatztermin angeboten. Sie werden benachrichtigt, sobald'
                    + ' eineumbuchung wieder moeglich ist.';
            }
            Id recipient = null;
            User booker = o.bookerUserId == null ? null : bookers.get(o.bookerUserId);
            if (booker != null && booker.IsActive) {
                recipient = booker.Id;
            } else {
                Id ownerId = o.contactId == null ? null : ownerByContact.get(o.contactId);
                User owner = ownerId == null ? null : ownerUsers.get(ownerId);
                if (owner != null && owner.IsActive) {
                    recipient = owner.Id;
                } else {
                    // PO-Ruling 3: "neither -> logged, not delivered".
                    System.debug('SCRUM-577 RebookingNotifier: no deliverable '
                        + 'recipient for booking ' + o.oldBookingId
                        + ' (booker inactive/missing, no active account owner)'
                        + ' - logged, not delivered.');
                    continue;
                }
            }
            notices.add(new Notice(recipient, subject, body));
        }
        send(notices);
    }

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
                System.debug('SCRUM-577 RebookingNotifier: feed post failed: ' + e.getMessage());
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
            Messaging.SingleEmailMessage m = BookingPromotionNotifier.buildMessage(
                u.Email, name, String.join(subjects, ' | '), String.join(bodies, '\n\n'));
            if (m != null) {
                mails.add(m);
            }
        }
        sendAll(mails);
    }

    /** Versand mit E-Mail-Limit-Check (Haus 428/537), Form wie 575. */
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
