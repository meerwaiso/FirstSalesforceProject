/**
 * [SCRUM-550] KontingentNotifyJob — taegliche Benachrichtigung bei
 * Schwellenwert-Unterschreitung (AC9, Design ADR-6, U2).
 *
 * Kandidaten je Block (QueryLocator, chunked 50):
 *  - NICHT abgelaufen (Ablaufdatum__c >= TODAY — abgelaufene Blöcke
 *    werden nicht gemeldet), Rest_Stunden__c > 0, und
 *  - Aus_Altdaten_Import__c = false (Migrationsblocks werden NIE
 *    benachrichtigt, AC11/U3).
 * Schwellen (je Block entkoppelt, max. 2 Mails lifetime — U2):
 *  - Fast leer:  Rest <= Fast_Leer_Prozent__c/100 * Anfangs_Stunden
 *                UND Notify_Low_Stock__c = null
 *                -> Mail + Notify_Low_Stock__c = Today() (einmalig).
 *  - Ablauf bald: Days_To_Expiry <= Ablauf_Warn_Tage
 *                UND Notify_Ablauf__c = null
 *                -> Mail + Notify_Ablauf__c = Today() (einmalig).
 * Config: EIN Kontingent_Config__c-Record (Single-Record-Konvention);
 * fehlt er, greifen die Defaults 20 % / 30 Tage (Design § 2.5).
 *
 * Empfaenger: Account.OwnerId. Kanal: Inline-Messaging.SingleEmailMessage
 * (Haus-Prezedenz CampaignOverBudgetNotifier — kein EmailTemplate-
 * Verzeichnis im Repo). buildMessage ist SOQL-frei und rein, sendAll
 * prüft das E-Mail-Limit vor dem Versand (Haus 428/537) — kein
 * Hard-Fail bei erschoepftem Limit. Notify-Felder sind Engine-Space:
 * Update SYSTEM_MODE (ADR-1), write-only-on-change.
 *
 * Scheduling ist ein ORG-STEP (Laufzeit-Objekt, kein Deploy):
 *   System.schedule('SCRUM-550 KontingentNotify', '0 0 4 * * ?',
 *                   new KontingentNotifyScheduler());
 * Kollisionsbefund 22.12. (Notizen-dev): Test-Org hat 0 geplante
 * CronTriggers; 04:00 ist im Repo nur VORSCHLAG (AccountSatisfaction,
 * nicht eingeplant) + CommissionStatement (1. im Monat). Design sagt
 * 04:00 — CRON bleibt 04:00, Befund im Handoff benannt.
 *
 * @author developer-agent
 * @date 2026-12-22
 */
// House shape (GroupRollupNightlyBatch): Batchable<SObject> — ein
// Database.QueryLocator ist Iterable<SObject> und erfuellt NICHT
// Iterable<CustomObject> (gemessen: Deploy-Fehler 2026-12-10).
public without sharing class KontingentNotifyJob
        implements Database.Batchable<SObject>, Database.Stateful {

    public static final Integer DEFAULT_BATCH_SIZE = 50;

    /** Defaults, wenn kein Config-Record existiert (Design § 2.5). */
    private static final Decimal DEFAULT_FAST_LEER_PROZENT = 20;
    private static final Integer DEFAULT_ABLAUF_WARN_TAGE = 30;

    @TestVisible
    private Integer mailsSent = 0;
    @TestVisible
    private Integer blocksChecked = 0;

    public Database.QueryLocator start(Database.BatchableContext bc) {
        // SYSTEM_MODE: der Scheduler startet ohne User-Kontext; die
        // Haus-Pattern (DecisionMakerBackfillBatch/GroupRollupNightlyBatch).
        return Database.getQueryLocator(
            'SELECT Id, Account__c, Account__r.Name, Account__r.OwnerId, '
            + 'Account__r.Owner.Email, Account__r.Owner.Name, '
            + 'Anfangs_Stunden__c, Rest_Stunden__c, Ablaufdatum__c, '
            + 'Notify_Low_Stock__c, Notify_Ablauf__c '
            + 'FROM Stundenblock__c '
            + 'WHERE Aus_Altdaten_Import__c = false '
            + 'AND Rest_Stunden__c > 0 '
            + 'AND Ablaufdatum__c >= TODAY',
            AccessLevel.SYSTEM_MODE);
    }

    public void execute(Database.BatchableContext bc, List<SObject> scope) {
        if (scope.isEmpty()) {
            return;
        }
        Decimal fastLeerPct = loadFastLeerProzent();
        Integer warnTage = loadAblaufWarnTage();
        Date today = Date.today();

        List<Messaging.SingleEmailMessage> mails =
            new List<Messaging.SingleEmailMessage>();
        List<Stundenblock__c> notifyUpdates = new List<Stundenblock__c>();

        for (SObject row : scope) {
            Stundenblock__c b = (Stundenblock__c) row;
            blocksChecked++;
            Boolean dirty = false;
            Stundenblock__c upd = new Stundenblock__c(Id = b.Id);

            Decimal anfang = b.Anfangs_Stunden__c == null ? 0 : b.Anfangs_Stunden__c;
            Decimal rest = b.Rest_Stunden__c == null ? 0 : b.Rest_Stunden__c;

            // Schwelle 1: fast leer (einmalig je Block + Schwelle, U2).
            if (b.Notify_Low_Stock__c == null && anfang > 0
                && rest <= (fastLeerPct / 100) * anfang) {
                Messaging.SingleEmailMessage m = buildMessage(
                    ownerEmail(b), ownerName(b), accountName(b),
                    'Ihr Stundenkontingent ist fast leer',
                    'Von den vorverkauften Stunden sind nur noch '
                    + fmt(rest) + ' von anfaenglich ' + fmt(anfang)
                    + ' Stunden vorhanden (Schwelle: ' + fmt(fastLeerPct)
                    + ' % der Anfangsstunden). Bitte das Kontingent '
                    + 'frühzeitig aufstocken.');
                if (m != null) {
                    mails.add(m);
                }
                upd.Notify_Low_Stock__c = today;
                dirty = true;
            }

            // Schwelle 2: Ablauf bald (einmalig je Block + Schwelle, U2).
            // Operanden-Reihenfolge GEMESSEN (Haus-Beleg CommissionStatementService
            // T4, live auf Test-Org: a.daysBetween(b) = b - a, negativ wenn
            // b VOR a liegt): days-to-expiry braucht today.daysBetween(Ablauf)
            // (= Ablauf - heute, positiv fuer Zukunft). Das alte
            // Ablauf.daysBetween(today) ist fuer JEDEN zukuenftigen Ablauf
            // negativ und damit immer <= warnTage — der Job hat jeden
            // Block als "laeuft ab" markiert (Probe TmpProbe550, 22.12.).
            Integer daysToExpiry = b.Ablaufdatum__c == null
                ? null : today.daysBetween(b.Ablaufdatum__c);
            if (b.Notify_Ablauf__c == null && daysToExpiry != null
                && daysToExpiry <= warnTage) {
                Messaging.SingleEmailMessage m = buildMessage(
                    ownerEmail(b), ownerName(b), accountName(b),
                    'Ihr Stundenkontingent laeuft bald ab',
                    'Die restlichen ' + fmt(rest) + ' Stunden laufen am '
                    + String.valueOf(b.Ablaufdatum__c) + ' ab (noch '
                    + daysToExpiry + ' Tag(e)). Bitte Uebertrag pruefen.');
                if (m != null) {
                    mails.add(m);
                }
                upd.Notify_Ablauf__c = today;
                dirty = true;
            }

            if (dirty) {
                notifyUpdates.add(upd);
            }
        }

        if (!notifyUpdates.isEmpty()) {
            // Notify-Felder sind Engine-Space (ADR-1): SYSTEM_MODE.
            Database.update(notifyUpdates, false, AccessLevel.SYSTEM_MODE);
        }
        sendAll(mails);
    }

    public void finish(Database.BatchableContext bc) {
        System.debug(LoggingLevel.INFO,
            'SCRUM-550 KontingentNotifyJob finished: blocks=' + blocksChecked
            + ' mails=' + mailsSent);
    }

    // ---------------------------------------------------------------- Config

    private static Decimal loadFastLeerProzent() {
        for (Kontingent_Config__c c : [
            SELECT Fast_Leer_Prozent__c FROM Kontingent_Config__c
            WITH SYSTEM_MODE LIMIT 1
        ]) {
            return c.Fast_Leer_Prozent__c == null
                ? DEFAULT_FAST_LEER_PROZENT : c.Fast_Leer_Prozent__c;
        }
        return DEFAULT_FAST_LEER_PROZENT;
    }

    private static Integer loadAblaufWarnTage() {
        for (Kontingent_Config__c c : [
            SELECT Ablauf_Warn_Tage__c FROM Kontingent_Config__c
            WITH SYSTEM_MODE LIMIT 1
        ]) {
            return c.Ablauf_Warn_Tage__c == null
                ? DEFAULT_ABLAUF_WARN_TAGE : Integer.valueOf(c.Ablauf_Warn_Tage__c);
        }
        return DEFAULT_ABLAUF_WARN_TAGE;
    }

    // ---------------------------------------------------------------- Message

    /**
     * Rein, SOQL-frei (Haus SCRUM428CaseConfirmation/537): gibt null
     * zurueck, wenn der Empfaenger keine E-Mail-Adresse hat — dann
     * bleibt die Notify-Markierung trotzdem gesetzt (einmalig je
     * Schwelle, U2).
     */
    @TestVisible
    public static Messaging.SingleEmailMessage buildMessage(
        String recipient, String recipientName, String accountName,
        String subjectLine, String bodyText) {
        if (recipient == null || recipient.trim().length() == 0) {
            return null;
        }
        Messaging.SingleEmailMessage m = new Messaging.SingleEmailMessage();
        m.setSubject('[Servicestunden] ' + accountName + ': ' + subjectLine);
        m.setPlainTextBody(
            'Guten Tag ' + (recipientName == null ? '' : recipientName) + ',\n\n'
            + bodyText + '\n\n'
            + 'Diese Nachricht wird nur einmal je Schwelle gesendet '
            + '(SCRUM-550, AC9).');
        m.setToAddresses(new List<String>{ recipient });
        return m;
    }

    /** E-Mail-Limit-Check vor dem Versand (Haus 428/537) — kein Hard-Fail. */
    private void sendAll(List<Messaging.SingleEmailMessage> mails) {
        if (mails.isEmpty()) {
            return;
        }
        Integer remaining = Limits.getLimitEmailInvocations()
            - Limits.getEmailInvocations();
        if (remaining <= 0) {
            System.debug(LoggingLevel.WARN,
                'SCRUM-550 notify: E-Mail-Limit erschoepft, ' + mails.size()
                + ' Mails uebersprungen (Notify-Markierungen bleiben).');
            return;
        }
        List<Messaging.SingleEmailMessage> sendable =
            new List<Messaging.SingleEmailMessage>();
            Integer take = Math.min(remaining, mails.size());
            for (Integer j = 0; j < take; j++) {
                sendable.add(mails.get(j));
            }
        Messaging.sendEmail(sendable);
        mailsSent += sendable.size();
    }

    // ---------------------------------------------------------------- Owner

    private static String ownerEmail(SObject row) {
        SObject acc = row.getSObject('Account__r');
        if (acc == null) {
            return null;
        }
        SObject owner = acc.getSObject('Owner');
        return owner == null ? null : (String) owner.get('Email');
    }

    private static String ownerName(SObject row) {
        SObject acc = row.getSObject('Account__r');
        if (acc == null) {
            return null;
        }
        SObject owner = acc.getSObject('Owner');
        return owner == null ? null : (String) owner.get('Name');
    }

    private static String accountName(SObject row) {
        SObject acc = row.getSObject('Account__r');
        return acc == null ? null : (String) acc.get('Name');
    }

    private static String fmt(Decimal d) {
        return d == null ? '0' : d.setScale(2).toPlainString();
    }
}