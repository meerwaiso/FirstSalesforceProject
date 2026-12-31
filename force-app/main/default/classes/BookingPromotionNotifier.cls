/**
 * [SCRUM-575] Benachrichtigung fuer auto-promote Buchungen (AC2).
 *
 * Haus-Pattern SCRUM-553 (DemoReservationNotifier), 1:1 uebernommen -
 * die 553-Klasse wird nicht ticketuebergreifend refaktoriert:
 *  - in-app = FeedItem auf dem User-Feed des Empfaengers,
 *  - E-Mail = inline Messaging.SingleEmailMessage (kein EmailTemplate-
 *    Verzeichnis im Repo), Limit-Check vor Versand (kein Hard-Fail),
 *  - Empfaenger bulk-sammelt und pro User dedupliziert,
 *  - Queries/Writes in SYSTEM_MODE (Haus 521 ADR-3),
 *  - @TestVisible sentInTest-Seam: E-Mail-Zeilen sind in der Test-Org
 *    nicht verifizierbar (Haus 537), der Seam erlaubt "wer wurde
 *    benachrichtigt"-Asserts.
 *
 * Empfaenger (PO-Ruling 3, Kommentar 25217): die Person, die die
 * (urspruenglich wartende) Buchung angelegt hat = Booking__c.CreatedById.
 * Fallback-Kette: inaktiver Bucher -> Konteigentuemmer (Account.OwnerId
 * via Contact); weder Bucher noch Kontoeigentuemmer -> geloggt, nicht
 * zugestellt.
 */
public without sharing class BookingPromotionNotifier {

    public class Promotion {
        public Id bookingId;
        public Id bookerUserId;   // CreatedById der Buchung
        public Id contactId;      // Contact__c der Buchung (fuer Fallback)
        public String dateLabel;  // z.B. "30.01.2027" fuer den Meldungstext
        public Promotion(Id bookingId, Id bookerUserId, Id contactId, String dateLabel) {
            this.bookingId = bookingId;
            this.bookerUserId = bookerUserId;
            this.contactId = contactId;
            this.dateLabel = dateLabel;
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

    public static void notifyPromotions(List<Promotion> promotions) {
        if (promotions == null || promotions.isEmpty()) {
            return;
        }
        sentInTest.clear();

        // Q1: Bucher-Users (Aktiv-Check fuer die Fallback-Kette).
        Set<Id> bookerIds = new Set<Id>();
        for (Promotion p : promotions) {
            if (p.bookerUserId != null) {
                bookerIds.add(p.bookerUserId);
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
        for (Promotion p : promotions) {
            User booker = p.bookerUserId == null ? null : bookers.get(p.bookerUserId);
            if ((booker == null || !booker.IsActive) && p.contactId != null) {
                fallbackContactIds.add(p.contactId);
            }
        }
        // Q2 (nur bei Fallback): Contact -> Account.OwnerId in EINER Query;
        // Q3 (nur bei Fallback): Owner-User-Aktivitaet/adresse.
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

        // Notices bauen: pro Promotion ein Empfaenger (Fallback-Kette),
        // Dedup pro User erfolgt in send().
        List<Notice> notices = new List<Notice>();
        for (Promotion p : promotions) {
            String body = 'SCRUM-575: Ihre Wartelisten-Buchung ' + p.bookingId
                + ' fuer den Termin ' + (p.dateLabel != null ? p.dateLabel : 'unbekannt')
                + ' wurde bestaetigt - ein Platz wurde frei und automatisch fuer Sie vergeben.';
            String subject = 'SCRUM-575: Platz bestaetigt';
            Id recipient = null;
            User booker = p.bookerUserId == null ? null : bookers.get(p.bookerUserId);
            if (booker != null && booker.IsActive) {
                recipient = booker.Id;
            } else {
                Id ownerId = p.contactId == null ? null : ownerByContact.get(p.contactId);
                User owner = ownerId == null ? null : ownerUsers.get(ownerId);
                if (owner != null && owner.IsActive) {
                    recipient = owner.Id;
                } else {
                    // PO-Ruling 3: "neither -> logged, not delivered".
                    System.debug('SCRUM-575 BookingPromotionNotifier: no deliverable '
                        + 'recipient for booking ' + p.bookingId + ' (booker inactive/missing, '
                        + 'no active account owner) - logged, not delivered.');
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
                System.debug('SCRUM-575 BookingPromotionNotifier: feed post failed: ' + e.getMessage());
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
     * Rein, SOQL-frei (Haus CampaignOverBudgetNotifier.buildMessage): null wenn
     * keine Adresse - dann bleibt nur der Feed-Post.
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
     * Versand mit E-Mail-Limit-Check vor dem Senden (Haus 428/537): wenn das
     * Limit erschoepft ist, wird nichts gesendet (kein Hard-Fail - der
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