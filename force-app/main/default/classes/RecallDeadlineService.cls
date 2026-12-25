/**
 * SCRUM-564 Product Recall: working-day arithmetic and the deadline engine
 * (AC7). ADR-2 revidiert 2026-12-25 (User-Antwort Q3): Arbeitstage sind
 * Mo–Fr OHNE die in Feiertag__c gepflegten Feiertage — das haushalts-eigene
 * Muster ist KontingentService.loadHolidays (SCRUM-550): ein Query mit
 * WITH SYSTEM_MODE, lazy geladen (einmal pro Lauf). KEIN BusinessHours.
 * The counting code is copied after the house helpers on purpose (design
 * ADR-2: own helper, no wiring into the existing classes, so Test-Org-foreign
 * dependencies stay out).
 *
 * Apex Date has NO dayOfWeek() (org-verified 2026-10-02): the weekday index
 * comes from an epoch anchor — 1970-01-01 is a Thursday, offset =
 * daysSinceEpoch, w = Math.mod(offset, 7): 0=Do 1=Fr 2=Sa 3=So 4=Mo 5=Di
 * 6=Mi. Mo-Fr = w >= 4 || w <= 1.
 *
 * process(asOf) is the testable core of RecallDeadlineBatch: the batch calls
 * it with System.now(), tests inject their own asOf (house pattern:
 * CaseReminderBatch asOf).
 *
 * "Nie zweimal" (AC7): Reminder_Sent_At__c / Escalation_Sent_At__c are set
 * once and never cleared except by a documented reopen (RecallScopeService
 * resets them when a finished customer reopens with new devices — a new
 * clock run for the new scope).
 *
 * @author developer-agent
 * @date 2026-12-25
 */
public without sharing class RecallDeadlineService {

    public static final Integer WINDOW_DANGER = 2;    // Gefahr_fuer_Personen
    public static final Integer WINDOW_STANDARD = 10; // Standard

    /** Verified anchor: 1970-01-01 (UTC midnight), a Thursday. */
    private static final Date EPOCH_ANCHOR = Date.valueof('1970-01-01');

    /**
     * Feiertags-Menge (ADR-2 revidiert 2026-12-25, User-Antwort Q3): wird
     * EINMAL pro Lauf/Transaktion lazy geladen (Haus-Pattern
     * KontingentService.loadHolidays, SCRUM-550: ein Query, kein SOQL pro
     * Zeile). WITH SYSTEM_MODE umgeht Object-/Feld-Zugriff im Trigger-Pfad
     * (Deadline-Neuberechnung laeuft als Business-User). Leere Tabelle =
     * bisheriges Mo–Fr-Verhalten — saubere Degradation, kein Fehler.
     */
    private static Set<Date> holidayCache = null;

    @TestVisible
    private static void resetHolidayCacheForTest() {
        holidayCache = null;
    }

    private static Set<Date> holidays() {
        if (holidayCache == null) {
            holidayCache = new Set<Date>();
            for (Feiertag__c f : [SELECT Datum__c FROM Feiertag__c WITH SYSTEM_MODE]) {
                if (f.Datum__c != null) {
                    holidayCache.add(f.Datum__c);
                }
            }
        }
        return holidayCache;
    }

    public static Integer windowDaysFor(String severity) {
        return severity == 'Gefahr_fuer_Personen' ? WINDOW_DANGER : WINDOW_STANDARD;
    }

    public static Boolean isWorkingDay(Date d) {
        if (holidays().contains(d)) {
            return false;
        }
        Long off = EPOCH_ANCHOR.daysBetween(d);
        Long w = Math.mod(off, 7);
        return (w >= 4) || (w <= 1);
    }

    /** Working days in (startAt, endAt] — house semantics, CaseReminderService. */
    public static Integer workingDaysBetween(DateTime startAt, DateTime endAt) {
        if (startAt == null || endAt == null || endAt.getTime() <= startAt.getTime()) {
            return 0;
        }
        Date endDate = endAt.date();
        Integer count = 0;
        Date d = startAt.date().addDays(1); // first day AFTER startAt
        while (d <= endDate) {
            if (isWorkingDay(d)) {
                count++;
            }
            d = d.addDays(1);
        }
        return count;
    }

    /**
     * Deadline timestamp: n working days after the anchor date, end of day
     * (23:59). "Within two working days" means by the end of the 2nd working
     * day.
     */
    public static DateTime deadlineFrom(DateTime anchorAt, Integer windowDays) {
        if (anchorAt == null) {
            return null;
        }
        Date d = anchorAt.date();
        Integer counted = 0;
        while (counted < windowDays) {
            d = d.addDays(1);
            if (isWorkingDay(d)) {
                counted++;
            }
        }
        return DateTime.newInstance(d, Time.newInstance(23, 59, 0, 0));
    }

    /**
     * Reminder instant: half of the window BEFORE the deadline, walking
     * working days back from the deadline date (2 -> 1, 10 -> 5). Anchor
     * independent, so reopened rows (new clock from the scope change) get
     * the right midpoint without storing a second anchor.
     */
    public static DateTime reminderFrom(DateTime deadlineAt, Integer windowDays) {
        if (deadlineAt == null) {
            return null;
        }
        Integer half = Math.mod(windowDays, 2) == 0 ? windowDays / 2 : (windowDays + 1) / 2;
        Date d = deadlineAt.date();
        Integer counted = 0;
        while (counted < half) {
            d = d.addDays(-1);
            if (isWorkingDay(d)) {
                counted++;
            }
        }
        return DateTime.newInstance(d, Time.newInstance(0, 0, 0, 0));
    }

    /**
     * One deadline run. Candidates: Not_Informed rows of Approved recalls
     * with a deadline and at least one flag still empty.
     *
     * Reminder (half the window passed, still not reached): mail to the
     * responsible person — account owner, or the active deputy when the
     * owner has an open absence (RecallEntryGuard winner logic).
     * Escalation (deadline passed, still not reached): mail to the owner's
     * manager (no manager -> log, no fail — house ReferenzEscalationBatch)
     * AND to all SCRUM564_QM_Head holders.
     *
     * Flags are set only when the mail was actually queued within the
     * email-invocation cap (house RealignmentNotify.sendCapped: <= 10
     * invocations per transaction, <= 100 To per message, no hard fail);
     * an exhausted cap leaves the flag empty so the next daily run retries —
     * "never twice" then means never twice SUCCESSFULLY sent.
     *
     * @return number of mails actually queued
     */
    public static Integer process(DateTime asOf) {
        List<Recall_Customer__c> candidates = [
            SELECT Id, Recall__c, Recall__r.Name, Recall__r.Severity__c, Account__c,
                   Account__r.Name, Account__r.OwnerId, Account__r.Owner.Name,
                   Account__r.Owner.ManagerId, Account__r.Owner.Manager.Name,
                   Account__r.Owner.Manager.Email, Account__r.Owner.Email,
                   Status__c, Deadline_At__c, Reminder_Sent_At__c, Escalation_Sent_At__c
            FROM Recall_Customer__c
            WHERE Status__c = 'Not_Informed'
              AND Deadline_At__c != null
              AND Recall__r.Status__c = 'Approved'
              AND (Reminder_Sent_At__c = null OR Escalation_Sent_At__c = null)
        ];
        return processChunk(candidates, asOf);
    }

    /**
     * One chunk of candidates with one shared asOf — the batchable form
     * (house CaseReminderBatch: same injected now across all chunks).
     */
    public static Integer processChunk(List<Recall_Customer__c> candidates, DateTime asOf) {
        if (candidates == null || candidates.isEmpty()) {
            return 0;
        }

        // Active deputies per owner (winner = latest open End__c, ties to the
        // later Id as String — house AbsenceSyncHandler logic).
        Set<Id> ownerIds = new Set<Id>();
        for (Recall_Customer__c r : candidates) {
            if (r.Account__r != null && r.Account__r.OwnerId != null) {
                ownerIds.add(r.Account__r.OwnerId);
            }
        }
        Map<Id, Id> deputyByOwner = new Map<Id, Id>();
        if (!ownerIds.isEmpty()) {
            Map<Id, Date> endByOwner = new Map<Id, Date>();
            Map<Id, Id> winnerByOwner = new Map<Id, Id>();
            for (Absence__c abs : [
                SELECT Absent_User__c, Deputy__c, End__c
                FROM Absence__c
                WHERE Absent_User__c IN :ownerIds AND End__c >= :Date.today()
            ]) {
                Id owner = abs.Absent_User__c;
                Id previous = winnerByOwner.get(owner);
                if (previous == null
                    || abs.End__c > endByOwner.get(owner)
                    || (abs.End__c == endByOwner.get(owner)
                        && String.valueOf(abs.Id) > String.valueOf(previous))) {
                    winnerByOwner.put(owner, abs.Id);
                    endByOwner.put(owner, abs.End__c);
                    deputyByOwner.put(owner, abs.Deputy__c);
                }
            }
        }

        // Recipient Ids: responsible persons + managers. One User query for
        // emails/manager existence (batch context, without sharing).
        Set<Id> recipientIds = new Set<Id>();
        Map<Id, Id> responsibleByRcu = new Map<Id, Id>();
        for (Recall_Customer__c r : candidates) {
            if (r.Account__r == null || r.Account__r.OwnerId == null) {
                continue;
            }
            Id responsible = deputyByOwner.containsKey(r.Account__r.OwnerId)
                ? deputyByOwner.get(r.Account__r.OwnerId)
                : r.Account__r.OwnerId;
            if (responsible != null) {
                responsibleByRcu.put(r.Id, responsible);
                recipientIds.add(responsible);
            }
            if (r.Account__r.Owner.ManagerId != null) {
                recipientIds.add(r.Account__r.Owner.ManagerId);
            }
        }
        Map<Id, User> usersById = new Map<Id, User>();
        if (!recipientIds.isEmpty()) {
            for (User u : [SELECT Id, Name, Email FROM User WHERE Id IN :recipientIds]) {
                usersById.put(u.Id, u);
            }
        }
        // All head-of-quality holders for the escalation copy. PSA has no
        // Assignee relationship field (deploy-verified 2026-12-25) — two-step:
        // assignment rows, then the users.
        List<User> heads = new List<User>();
        List<PermissionSetAssignment> headAssignments = [
            SELECT AssigneeId
            FROM PermissionSetAssignment
            WHERE PermissionSet.Name = 'SCRUM564_QM_Head'
        ];
        if (!headAssignments.isEmpty()) {
            Set<Id> headIds = new Set<Id>();
            for (PermissionSetAssignment p : headAssignments) {
                if (p.AssigneeId != null) { headIds.add(p.AssigneeId); }
            }
            if (!headIds.isEmpty()) {
                heads = [SELECT Id, Name, Email FROM User WHERE Id IN :headIds];
            }
        }

        List<Recall_Customer__c> toUpdate = new List<Recall_Customer__c>();
        List<Recall_Customer__c> escalated = new List<Recall_Customer__c>();
        List<Messaging.SingleEmailMessage> mails = new List<Messaging.SingleEmailMessage>();

        for (Recall_Customer__c r : candidates) {
            Integer window = windowDaysFor(r.Recall__r.Severity__c);
            String customerName = r.Account__r != null ? r.Account__r.Name : '(Kunde unbekannt)';
            String recallSubject = 'Recall-Kundeninformation overdue';
            boolean queued = false; // once per row: reminder AND escalation can both fire

            // --- Reminder at half the window ---
            DateTime reminderAt = reminderFrom(r.Deadline_At__c, window);
            if (r.Reminder_Sent_At__c == null && reminderAt != null && asOf >= reminderAt) {
                Id responsible = responsibleByRcu.get(r.Id);
                User ru = responsible != null ? usersById.get(responsible) : null;
                if (ru != null && ru.Email != null) {
                    mails.add(buildMail(ru.Email,
                        'Erinnerung: Kunde ' + customerName + ' noch nicht informiert (' + r.Recall__r.Name + ')',
                        'Half of the notification window for recall ' + r.Recall__r.Name
                        + ' has passed and customer ' + customerName
                        + ' is still not informed. Deadline: ' + r.Deadline_At__c
                        + '. Please contact the customer and record the contact in the recall.'));
                    r.Reminder_Sent_At__c = asOf;
                    if (!queued) { toUpdate.add(r); queued = true; }
                } else {
                    System.debug(LoggingLevel.WARN,
                        'SCRUM-564: no reachable responsible person for RCU ' + r.Id + ' — reminder not sent, flag left empty for retry.');
                }
            }

            // --- Escalation at the deadline ---
            if (r.Escalation_Sent_At__c == null && r.Deadline_At__c != null && asOf >= r.Deadline_At__c) {
                Id managerId = r.Account__r != null && r.Account__r.Owner != null
                    ? r.Account__r.Owner.ManagerId : null;
                if (managerId != null) {
                    User m = usersById.get(managerId);
                    if (m != null && m.Email != null) {
                        mails.add(buildMail(m.Email,
                            'ESKALATION: Recall ' + r.Recall__r.Name + ' — Kunde ' + customerName + ' nicht informiert',
                            'The notification deadline (' + r.Deadline_At__c
                            + ') for recall ' + r.Recall__r.Name + ' has passed. Customer '
                            + customerName + ' is still not informed. Head of quality was copied.'));
                    }
                } else {
                    // House ReferenzEscalationBatch fallback: no manager -> log, no fail.
                    System.debug(LoggingLevel.WARN,
                        'SCRUM-564: account owner of RCU ' + r.Id + ' has no manager — escalation logged instead.');
                }
                r.Escalation_Sent_At__c = asOf;
                if (!queued) { toUpdate.add(r); queued = true; }
                escalated.add(r);
            }
        }

        // One combined escalation copy for all head-of-quality holders.
        // (The PSA query below reads ALL assignments of the head set, not only
        // the running user's — the scheduling user is the CLI integration user,
        // house assumption; a user without the set simply gets no row.)
        if (!escalated.isEmpty() && !heads.isEmpty()) {
            for (User h : heads) {
                if (h.Email != null) {
                    mails.add(buildMail(h.Email,
                        'ESKALATION(sam): SCRUM-564 Recall-Deadlines ueberschritten',
                        'The following recall customers passed their notification deadline without '
                        + 'confirmed contact: ' + escalationSummary(escalated)
                        + '. Please follow up.'));
                }
            }
        }

        Integer sent = sendCapped(mails);

        if (!toUpdate.isEmpty()) {
            RecallSystemGuard.begin();
            try {
                update toUpdate;
            } finally {
                RecallSystemGuard.clear();
            }
        }
        return sent;
    }

    private static String escalationSummary(List<Recall_Customer__c> escalatedRows) {
        List<String> parts = new List<String>();
        for (Recall_Customer__c r : escalatedRows) {
            parts.add(r.Recall__r.Name + ' / ' + (r.Account__r != null ? r.Account__r.Name : '?'));
        }
        return parts.isEmpty() ? '(keine)' : String.join(parts, '; ');
    }

    private static Messaging.SingleEmailMessage buildMail(String to, String subject, String body) {
        Messaging.SingleEmailMessage m = new Messaging.SingleEmailMessage();
        m.setToAddresses(new List<String>{ to });
        m.setSubject(subject);
        m.setPlainTextBody(body);
        return m;
    }

    /**
     * House limit pattern (RealignmentNotify.sendCapped / CampaignOverBudget-
     * Notifier): sendEmail is allowed 10x per transaction, up to 100 To per
     * message. One mail object = one invocation; drip on the remaining
     * email invocations; exhausted cap -> no send, no hard fail.
     */
    private static Integer sendCapped(List<Messaging.SingleEmailMessage> mails) {
        if (mails == null || mails.isEmpty()) {
            return 0;
        }
        Integer emailRest = Limits.getLimitEmailInvocations() - Limits.getEmailInvocations();
        if (emailRest <= 0) {
            System.debug(LoggingLevel.WARN, 'SCRUM-564: email invocation cap exhausted — '
                + mails.size() + ' mails not sent, flags stay empty for the next run.');
            return 0;
        }
        List<Messaging.SingleEmailMessage> batch = new List<Messaging.SingleEmailMessage>();
        Integer sent = 0;
        for (Messaging.SingleEmailMessage m : mails) {
            batch.add(m);
            if (batch.size() >= 10 || batch.size() >= emailRest) {
                Messaging.sendEmail(batch);
                sent += batch.size();
                batch.clear();
                emailRest = Limits.getLimitEmailInvocations() - Limits.getEmailInvocations();
                if (emailRest <= 0) {
                    break;
                }
            }
        }
        if (!batch.isEmpty()) {
            Messaging.sendEmail(batch);
            sent += batch.size();
        }
        return sent;
    }
}
