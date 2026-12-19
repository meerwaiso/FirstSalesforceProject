/**
 * [SCRUM-544] Nachtlauf der DSGVO-Löschung (Build-Spec docs/SCRUM-544-design.md §3).
 *
 * QueryLocator über NUR die fälligen, offenen Löschanfragen
 * (Status 'Offen', Eingangsdatum gesetzt, Fälligkeit <= heute — das
 * Formelfeld Loeschanfrage_Faellig_am__c = Eingang + 30 Tage), 200er-Chunks,
 * kurze DML-Transaction je Chunk, KEIN SELECT/DML pro Rekord im Loop
 * (Haus-Pattern 1:1 AccountReactivationBatch/SCRUM-388, daselbst belegtes
 * Org-Verhalten: without sharing umgeht Sharing, NICHT FLS).
 *
 * Pro Chunk:
 *  - Offene-Case-Prüfung:   Case   WHERE ContactId IN :chunkIds AND IsClosed=false
 *  - Offene-Deal-Prüfung:   Opportunity WHERE AccountId IN :accountIds AND IsClosed=false
 *    (O-2 account-basiert — PO-Empfehlung, konservativ; gekapselt in
 *    collectOpenDealAccountIds(), umstellbar falls der User enger entscheidet)
 *
 *  - BLOCKIERT (offener Case ODER offener Deal auf dem Account):
 *      Status bleibt 'Offen' (ADR-5: „Blockiert" ist kein eigener Status),
 *      Owner-Benachrichtigung per E-Mail — Dedup über
 *      Loeschanfrage_Benachrichtigung_Zuletzt__c: einmal bei Fristablauf,
 *      danach frühestens nach NOTIFICATION_INTERVAL_DAYS (7) — O-4-PO-Vorschlag
 *      „einmal + wöchentlich bis behoben". Ein Sammelversand pro Owner je
 *      Chunk (Messaging.sendEmail), kein Tages-Spam.
 *
 *  - NICHT blockiert: Anonymisierung (ADR-3) — PII-Felder auf null/Placeholder
 *      setzen, Status 'Geloescht', Loeschung_Ausgefuehrt_Am__c = now(),
 *      Loeschanfrage_Prozess__c = 'Automatisch' (AK3+AK5). Kontakt bleibt mit
 *      Account, Fällen, Deals und Activities erhalten (kein delete).
 *      Placeholder-Konvention für das required-Felder-Problem: LastName wird
 *      auf 'GELÖSCHT' gesetzt (O-1: finale Konvention = DPO-Freigabe vor Test).
 *
 * Idempotenz: die Query liest Status/Fälligkeit mit; ein zweiter Lauf ohne
 * Datenänderung findet keine fällige 'Offen'-Anfrage mehr und toucht 0.
 *
 * AK5 — keine PII in Logs: die finish-Debug-Zeilen zählen nur; alte Werte
 * werden nirgends geschrieben oder geloggt. Field-History-Tracking für die
 * PII-Felder muss aus sein (Vorbedingung P-1, Org-Schritt @devops-agent) —
 * sonst landeten alte Werte in der Historie.
 *
 * FLS: async DML — der Lauf-User (Scheduler-Kontext) braucht Edit auf die
 * geschriebenen Felder; für den Consent-Write greift SCRUM531_MarketingConsent_
 * System (Design §4: wiederverwenden, kein zweites PS). Org-Schritt S3.
 *
 * @author developer-agent
 * @date 2026-12-19
 */
public without sharing class ContactErasureBatch
        implements Database.Batchable<SObject>, Database.Stateful {

    public static final Integer DEFAULT_BATCH_SIZE = 200;
    /** O-4-PO-Vorschlag: einmal bei Fristablauf, danach wöchentlich bis behoben. */
    public static final Integer NOTIFICATION_INTERVAL_DAYS = 7;

    private static final String ST_OFFEN = 'Offen';
    private static final String ST_GELOESCHT = 'Geloescht';
    private static final String PROZESS_AUTOMATISCH = 'Automatisch';

    /** PII-Scope gemäß Org-Enumerierung (Design-Befund, O-1-Baseline). */
    private static final String PII_FIELDS =
        'FirstName, LastName, Email, Phone, MobilePhone, HomePhone, OtherPhone, ' +
        'AssistantPhone, Fax, MailingStreet, MailingCity, MailingState, ' +
        'MailingPostalCode, MailingCountry, OtherStreet, OtherCity, OtherState, ' +
        'OtherPostalCode, OtherCountry, Birthdate';

    private static final String CONTROL_FIELDS =
        'Id, AccountId, OwnerId, Loeschanfrage_Datum__c, Loeschanfrage_Faellig_am__c, ' +
        'Loeschanfrage_Status__c, Loeschanfrage_Benachrichtigung_Zuletzt__c';

    private final Date asOf;
    private final Integer batchSize;
    private Integer processed;
    private Integer anonymized;
    private Integer blocked;
    private Integer notificationsSent;

    public ContactErasureBatch() {
        this(System.today(), DEFAULT_BATCH_SIZE);
    }

    @TestVisible
    public ContactErasureBatch(Date asOf, Integer batchSize) {
        this.asOf = asOf;
        this.batchSize = (batchSize == null) ? DEFAULT_BATCH_SIZE : batchSize;
        this.processed = 0;
        this.anonymized = 0;
        this.blocked = 0;
        this.notificationsSent = 0;
    }

    @TestVisible public Integer getProcessed()         { return processed; }
    @TestVisible public Integer getAnonymized()       { return anonymized; }
    @TestVisible public Integer getBlocked()          { return blocked; }
    @TestVisible public Integer getNotificationsSent(){ return notificationsSent; }
    @TestVisible public Integer getBatchSize()        { return batchSize; }

    public Database.QueryLocator start(Database.BatchableContext ctx) {
        return Database.getQueryLocator(
            'SELECT ' + PII_FIELDS + ', ' + CONTROL_FIELDS + ' FROM Contact ' +
            'WHERE Loeschanfrage_Status__c = \'' + ST_OFFEN + '\' ' +
            'AND Loeschanfrage_Datum__c != null ' +
            'AND Loeschanfrage_Faellig_am__c <= TODAY');
    }

    public void execute(Database.BatchableContext ctx, List<Contact> scope) {
        Set<Id> contactIds = new Set<Id>();
        Set<Id> accountIds = new Set<Id>();
        for (Contact c : scope) {
            contactIds.add(c.Id);
            if (c.AccountId != null) {
                accountIds.add(c.AccountId);
            }
        }

        // Offene Cases je Kontakt (1 Aggregate-SOQL je Chunk)
        Set<Id> blockedByCase = new Set<Id>();
        for (AggregateResult ar : [
                SELECT ContactId, COUNT(Id) cnt
                FROM Case
                WHERE ContactId IN :contactIds AND IsClosed = false
                GROUP BY ContactId]) {
            blockedByCase.add((Id) ar.get('ContactId'));
        }

        // Offene Deals account-basiert (O-2; 1 Aggregate-SOQL je Chunk)
        Set<Id> blockedByDealAccounts = collectOpenDealAccountIds(accountIds);

        List<Contact> toUpdate = new List<Contact>();
        // Owner -> Sammelmail über alle blockierten Kontakte dieses Chunks
        Map<Id, List<Contact>> blockedByOwner = new Map<Id, List<Contact>>();
        Set<Id> ownersToNotify = new Set<Id>();
        DateTime cutoff = asOf.addDays(-NOTIFICATION_INTERVAL_DAYS);

        for (Contact c : scope) {
            // Defensive Eligibility-Prüfung: der QueryLocator filtert auf
            // fällige 'Offen'-Anfragen; execute() verarbeitet nicht blind,
            // was ihm übergeben wird (gemessen 2026-12-19: ein Test-Lauf mit
            // fremdem Scope anonymisierte eine zurückgezogene Anfrage).
            if (c.Loeschanfrage_Status__c != ST_OFFEN
                    || c.Loeschanfrage_Faellig_am__c == null
                    || c.Loeschanfrage_Faellig_am__c > asOf) {
                continue;
            }

            Boolean isBlocked = blockedByCase.contains(c.Id)
                    || (c.AccountId != null && blockedByDealAccounts.contains(c.AccountId));

            if (isBlocked) {
                // AK4/ADR-5: Status bleibt 'Offen', Fälligkeit ist überfällig.
                blocked++;
                List<Contact> ownerContacts = blockedByOwner.get(c.OwnerId);
                if (ownerContacts == null) {
                    ownerContacts = new List<Contact>();
                    blockedByOwner.put(c.OwnerId, ownerContacts);
                }
                ownerContacts.add(c);
                Boolean dueNow = c.Loeschanfrage_Benachrichtigung_Zuletzt__c == null;
                Boolean repeatDue = !dueNow
                        && c.Loeschanfrage_Benachrichtigung_Zuletzt__c < cutoff;
                if (dueNow || repeatDue) {
                    ownersToNotify.add(c.OwnerId);
                }
                continue;
            }

            // AK3+AK5: anonymisieren, Kontakt bleibt mit allen Beziehungen.
            anonymize(c);
            c.Loeschanfrage_Status__c = ST_GELOESCHT;
            c.Loeschung_Ausgefuehrt_Am__c = DateTime.now();
            c.Loeschanfrage_Prozess__c = PROZESS_AUTOMATISCH;
            toUpdate.add(c);
            anonymized++;
        }

        // Dedup-Marker der zu benachrichtigenden blockierten Kontakte setzen
        // (EIN DML je Chunk); Kontakte im offenen Dedup-Fenster bleiben unangetastet.
        for (Id ownerId : ownersToNotify) {
            for (Contact c : blockedByOwner.get(ownerId)) {
                c.Loeschanfrage_Benachrichtigung_Zuletzt__c = DateTime.now();
                toUpdate.add(c);
            }
        }

        if (!toUpdate.isEmpty()) {
            update toUpdate;   // EIN DML je Chunk (Haus-Pattern)
        }

        sendBlockedNotifications(blockedByOwner, ownersToNotify);
        processed += scope.size();
    }

    /**
     * O-2 (account-basiert, PO-Empfehlung): blockiert, wenn IRGENDEINE
     * offene Opportunity (IsClosed=false) auf dem Account des Kontakts liegt.
     * Bei einer engeren User-Entscheidung (nur Kontaktrollen) würde hier
     * statt AccountId auf OpportunityContactRole.ContactId umgestellt.
     */
    @TestVisible
    private static Set<Id> collectOpenDealAccountIds(Set<Id> accountIds) {
        Set<Id> result = new Set<Id>();
        if (accountIds.isEmpty()) {
            return result;
        }
        for (AggregateResult ar : [
                SELECT AccountId, COUNT(Id) cnt
                FROM Opportunity
                WHERE AccountId IN :accountIds AND IsClosed = false
                GROUP BY AccountId]) {
            result.add((Id) ar.get('AccountId'));
        }
        return result;
    }

    /**
     * ADR-3: Werte durch Nicht-PII ersetzen — blank wo die Plattform es
     * erlaubt, Placeholder wo ein Feld required ist (LastName). Kontakt
     * bleibt bestehen; keine alten Werte in Logs/Feldern (AK5).
     */
    private static void anonymize(Contact c) {
        c.FirstName = null;
        c.LastName = 'GELÖSCHT';   // LastName ist required — Placeholder (O-1: DPO-Konvention)
        c.Email = null;
        c.Phone = null;
        c.MobilePhone = null;
        c.HomePhone = null;
        c.OtherPhone = null;
        c.AssistantPhone = null;
        c.Fax = null;
        c.MailingStreet = null;
        c.MailingCity = null;
        c.MailingState = null;
        c.MailingPostalCode = null;
        c.MailingCountry = null;
        c.OtherStreet = null;
        c.OtherCity = null;
        c.OtherState = null;
        c.OtherPostalCode = null;
        c.OtherCountry = null;
        c.Birthdate = null;
    }

    /**
     * AK4-Benachrichtigung: EIN Sammelversand pro Owner je Chunk
     * (Messaging.sendEmail sammelt). Dedup über
     * Loeschanfrage_Benachrichtigung_Zuletzt__c (siehe execute).
     * Kein PII-Write, nur E-Mail an den ohnehin berechtigten Owner.
     */
    private void sendBlockedNotifications(
            Map<Id, List<Contact>> blockedByOwner, Set<Id> ownersToNotify) {
        if (ownersToNotify.isEmpty()) {
            return;
        }
        Map<Id, User> owners = new Map<Id, User>([
            SELECT Id, Name, Email FROM User WHERE Id IN :ownersToNotify]);

        List<Messaging.SingleEmailMessage> mails =
                new List<Messaging.SingleEmailMessage>();
        for (Id ownerId : ownersToNotify) {
            User owner = owners.get(ownerId);
            if (owner == null || owner.Email == null) {
                continue;   // ohne E-Mail-Adresse nichts zustellbar — kein Fehlschlag
            }
            List<Contact> contacts = blockedByOwner.get(ownerId);
            Messaging.SingleEmailMessage mail = new Messaging.SingleEmailMessage();
            mail.setPlainTextBody(buildBlockedBody(contacts));
            mail.setSubject('DSGVO: Löschanfrage blockiert — ' + contacts.size()
                    + ' überfällige Anfrage(n)');
            // KEIN setWhatId: die Org lehnt Contact als Task-WhatId ab
            // (INVALID_ID_FIELD „SaveAsActivity is not allowed …", gemessen
            // 2026-12-19) — der Kontaktbezug steht im Text.
            mail.setReplyTo(owner.Email);
            mail.setSenderDisplayName('SCRUM-544 Löschprozess');
            mail.setToAddresses(new List<String>{ owner.Email });
            mails.add(mail);
        }
        if (!mails.isEmpty()) {
            Messaging.sendEmail(mails);
            notificationsSent += mails.size();
        }
    }

    private static String buildBlockedBody(List<Contact> contacts) {
        String body = 'Die folgende Loeschanfrage(n) sind faellig, werden aber '
            + 'durch offene Faelle/Deals blockiert und warten auf Abschluss:\n\n';
        for (Contact c : contacts) {
            body += '- Kontakt ' + c.Id + ' (Account ' + c.AccountId + '), '
                    + 'Faelligkeit ' + c.Loeschanfrage_Faellig_am__c + '\n';
        }
        body += '\nBitte die offenen Fälle/Deals abschließen — der Löschlauf '
                + '(ContactErasureBatch, täglich 1 Uhr) anonymisiert den Kontakt '
                + 'sobald kein Blocker mehr besteht.';
        return body;
    }

    public void finish(Database.BatchableContext ctx) {
        // AK5: nur Zähler, keine PII in Logs.
        System.debug('ContactErasureBatch: processed=' + processed +
                     ' anonymized=' + anonymized +
                     ' blocked=' + blocked +
                     ' notifications=' + notificationsSent);
    }
}