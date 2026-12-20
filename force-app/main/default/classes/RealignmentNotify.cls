/**
 * [SCRUM-547] Owner-Benachrichtigung zum Ausführungszeitpunkt
 * (ADR-7/D-5: die Meldung beschreibt, was TATSÄCHLICH bewegt wurde —
 * Exclusions, offene Key-Account-Entscheidungen, Stellvertretung und
 * Fehler ändern die Liste).
 *
 * Alt-Owner = 'Verlust'-Liste, Ziel-/Final-Owner = 'Gewinn'-Liste, bei
 * 'Stellvertretung' zusätzlich der Stellvertreter (D-5). Je E-Mail: Kunde +
 * offene Deals (Name+Amount) als Liste (Haus CampaignOverBudgetNotifier:
 * buildMessage/Bodies REIN und SOQL-frei, damit unit-testbar; E-Mails sind
 * in der Test-Org nicht als EmailMessage-Zeilen messbar — Deliverability).
 *
 * Chunking (Design §2.8): gegen die offizielle Doku geprüft (2026-12-20,
 * Salesforce Apex-Ref "Messaging Class"): sendEmail ist je Transaktion 10×
 * zulässig, je SingleEmailMessage bis zu 100 "To"-Empfänger. Ein Owner =
 * eine E-Mail; > 10 Owner => mehrere Async-Jobs (je Chunk ≤ 10 Owner, je
 * Chunk EIN sendEmail-Aufruf). Zusätzlich Haus-Check Limits.
 * getEmailInvocations() vor dem Versand (kein Hard-Fail bei erschöpftem
 * Limit — dann bleibt die Traceability im Objekt, der Versand entfällt).
 *
 * @author developer-agent
 * @date 2026-12-20
 */
public without sharing class RealignmentNotify {

    /** Owner je E-Mail-Chunk (Design §2.8: > 10 Owner => mehrere Jobs). */
    public static final Integer OWNERS_PER_CHUNK = 10;

    public class NotifyJob implements Queueable {
        private final Id planId;
        private final List<Id> ownerIds;

        public NotifyJob(Id planId, List<Id> ownerIds) {
            this.planId = planId;
            this.ownerIds = ownerIds;
        }

        public void execute(QueueableContext ctx) {
            sendForOwners(planId, ownerIds);
        }
    }

    /**
     * Aufruf aus RealignmentExecutorJob (letztes Kettenglied, finishChain()): betroffene Owner
     * (Previous/Final/Deputy) sammeln, in Chunks ≤ OWNERS_PER_CHUNK
     * aufteilen, je Chunk einen Async-Job enqueued.
     */
    public static void enqueueForPlan(Id planId) {
        Set<Id> ownerIds = new Set<Id>();
        for (Realignment_Move__c row : [
                SELECT Previous_Owner__c, Final_Owner__c, Deputy__c
                FROM Realignment_Move__c
                WHERE Realignment__c = :planId
                  AND (Status__c = 'Verschoben' OR Status__c = 'Stellvertretung')]) {
            if (row.Previous_Owner__c != null) {
                ownerIds.add(row.Previous_Owner__c);
            }
            if (row.Final_Owner__c != null) {
                ownerIds.add(row.Final_Owner__c);
            }
            if (row.Deputy__c != null) {
                ownerIds.add(row.Deputy__c);
            }
        }
        if (ownerIds.isEmpty()) {
            return;
        }
        // Deterministische Chunk-Reihenfolge (Id-Aufzählung ist unstabil).
        // Apex hat KEIN List.subList — manueller Slice.
        List<Id> sorted = new List<Id>(ownerIds);
        sorted.sort();
        // TEST-KONTEXT-LIMIT (Haus-428-Probe 2026-09-24; gemessen 2026-12-20,
        // Run 707WU00001brqWyYAI): Eine Queueable-Tx darf im Test-Kontext
        // höchstens EIN WEITERES async Job enqueuen ('Maximum stack depth
        // has been reached' beim zweiten). Der 527-Trigger hat das Slot
        // durch den ForecastRecalc-Enqueue beim Owner-Wechsel bereits
        // verbraucht — daher im Test synchron versenden (Haus-Präzedenz
        // SCRUM-497: !Test.isRunningTest()-Guard). In Prod bleibt der
        // Chunk-Enqueue unverändert (jeder NotifyJob-Tx bekommt ein
        // frisches 10-Email-Invocation-Limit).
        Boolean sync = Test.isRunningTest();
        for (Integer i = 0; i < sorted.size(); i += OWNERS_PER_CHUNK) {
            List<Id> chunk = new List<Id>();
            for (Integer j = i;
                 j < Math.min(i + OWNERS_PER_CHUNK, sorted.size()); j++) {
                chunk.add(sorted.get(j));
            }
            if (sync) {
                sendForOwners(planId, chunk);
            } else {
                System.enqueueJob(new NotifyJob(planId, chunk));
            }
        }
    }

    /**
     * Versand für einen Owner-Chunk: je Owner eine Verlust- bzw. Gewinn-
     * E-Mail. Die Bodies kommen aus den reinen Service-Funktionen
     * (RealignmentService.buildListBody/lossSubject/gainSubject) und sind
     * damit ohne Org-Datum testbar.
     *
     * @return die Anzahl tatsächlich versendeter E-Mails (test-beobachtbar;
     *         Messaging.sendEmail versendet im Test-Kontext nicht).
     */
    public static Integer sendForOwners(Id planId, List<Id> ownerIds) {
        if (ownerIds == null || ownerIds.isEmpty()) {
            return 0;
        }
        SalesRegionRealignment__c plan = [
            SELECT Id, Name
            FROM SalesRegionRealignment__c
            WHERE Id = :planId
            LIMIT 1
        ];
        String planName = (plan != null) ? plan.Name : String.valueOf(planId);

        // Zeilen des Plans, in denen die Chunk-Owner vorkommen (Previous =
        // Verlust, Final/Deputy = Gewinn).
        List<Realignment_Move__c> rows = [
            SELECT Account__c, Previous_Owner__c, Target_Owner__c,
                   Final_Owner__c, Deputy__c, Status__c
            FROM Realignment_Move__c
            WHERE Realignment__c = :planId
        ];
        Map<Id, List<Realignment_Move__c>> lossesByOwner =
            new Map<Id, List<Realignment_Move__c>>();
        Map<Id, List<Realignment_Move__c>> gainsByOwner =
            new Map<Id, List<Realignment_Move__c>>();
        Set<Id> accountIds = new Set<Id>();
        for (Realignment_Move__c row : rows) {
            boolean relevant = false;
            for (Id uid : ownerIds) {
                if (row.Previous_Owner__c == uid
                    || row.Final_Owner__c == uid
                    || row.Deputy__c == uid) {
                    relevant = true;
                    break;
                }
            }
            if (!relevant) {
                continue;
            }
            if (row.Account__c != null) {
                accountIds.add(row.Account__c);
            }
            if (ownerIds.contains(row.Previous_Owner__c)) {
                addIfAbsent(lossesByOwner, row.Previous_Owner__c, row);
            }
            Id gainer = (row.Final_Owner__c != null)
                ? row.Final_Owner__c : row.Target_Owner__c;
            if (ownerIds.contains(gainer)) {
                addIfAbsent(gainsByOwner, gainer, row);
            }
            if (row.Status__c == 'Stellvertretung'
                && row.Deputy__c != null
                && ownerIds.contains(row.Deputy__c)) {
                addIfAbsent(gainsByOwner, row.Deputy__c, row);
            }
        }

        // Kundennamen + offene Deals je account in BULK (keine SOQL im Loop).
        Map<Id, String> accountNames = new Map<Id, String>();
        for (Account a : [
                SELECT Id, Name FROM Account WHERE Id IN :accountIds]) {
            accountNames.put(a.Id, a.Name);
        }
        Map<Id, List<String>> dealsByAccount = new Map<Id, List<String>>();
        for (Opportunity o : [
                SELECT AccountId, Name, Amount
                FROM Opportunity
                WHERE AccountId IN :accountIds AND IsClosed = false]) {
            if (!dealsByAccount.containsKey(o.AccountId)) {
                dealsByAccount.put(o.AccountId, new List<String>());
            }
            dealsByAccount.get(o.AccountId).add(
                RealignmentService.buildDealLine(o.Name, o.Amount));
        }

        // Empfänger-Adressen: EIN User-SELECT je Chunk.
        Set<Id> recipients = new Set<Id>(ownerIds);
        Map<Id, String> emailByName = new Map<Id, String>();
        for (User u : [
                SELECT Id, Name, Email FROM User WHERE Id IN :recipients]) {
            emailByName.put(u.Id, u.Email);
        }

        List<Messaging.SingleEmailMessage> mails =
            new List<Messaging.SingleEmailMessage>();
        for (Id uid : ownerIds) {
            String email = emailByName.get(uid);
            if (email == null || email.trim() == '') {
                continue; // ohne Adresse keine E-Mail (Haus 537: kein Hard-Fail)
            }
            List<Realignment_Move__c> losses = lossesByOwner.get(uid);
            List<Realignment_Move__c> gains = gainsByOwner.get(uid);
            if (losses != null && !losses.isEmpty()) {
                mails.add(buildMail(email, planName,
                    RealignmentService.lossSubject(planName),
                    RealignmentService.buildListBody(planName,
                        'Die folgenden Kunden geben Sie durch die Regionsumplanung '
                        + 'ab (offene Arbeit zieht mit):',
                        customerLines(losses, accountNames, dealsByAccount))));
            }
            if (gains != null && !gains.isEmpty()) {
                mails.add(buildMail(email, planName,
                    RealignmentService.gainSubject(planName),
                    RealignmentService.buildListBody(planName,
                        'Die folgenden Kunden erhalten Sie durch die '
                        + 'Regionsumplanung (offene Arbeit zieht mit):',
                        customerLines(gains, accountNames, dealsByAccount))));
            }
        }
        Integer sent = sendCapped(mails);
        System.debug('SCRUM-547 NOTIFY plan ' + planId + ': ' + mails.size()
            + ' Mails gebaut, ' + sent + ' versendet');
        return sent;
    }

    private static void addIfAbsent(
        Map<Id, List<Realignment_Move__c>> target, Id ownerId,
        Realignment_Move__c row) {
        if (ownerId == null) {
            return;
        }
        if (!target.containsKey(ownerId)) {
            target.put(ownerId, new List<Realignment_Move__c>());
        }
        target.get(ownerId).add(row);
    }

    private static List<String> customerLines(
        List<Realignment_Move__c> rows, Map<Id, String> accountNames,
        Map<Id, List<String>> dealsByAccount) {
        List<String> lines = new List<String>();
        for (Realignment_Move__c row : rows) {
            String name = accountNames.containsKey(row.Account__c)
                ? accountNames.get(row.Account__c)
                : String.valueOf(row.Account__c);
            lines.add(RealignmentService.buildCustomerLine(name,
                dealsByAccount.get(row.Account__c)));
        }
        return lines;
    }

    private static Messaging.SingleEmailMessage buildMail(
        String recipient, String planName, String subject, String body) {
        Messaging.SingleEmailMessage m = new Messaging.SingleEmailMessage();
        m.setToAddresses(new List<String>{recipient.trim()});
        m.setSubject(subject);
        m.setPlainTextBody(body);
        return m;
    }

    /**
     * Versand mit dem Haus-Limit-Check (CampaignOverBudgetNotifier.
     * sendAll): sendEmail ist je Transaktion 10× zulässig (Doku-geprüft,
     * 2026-12-20) — jeder Chunk ist EIN Aufruf (≤ 20 Mails: Verlust +
     * Gewinn je Owner, je Message ein "To"), gedrippt auf die restlichen
     * Email-Invocations; bei erschöpftem Limit entfällt der Versand
     * (kein Hard-Fail — die Traceability liegt im Objekt).
     */
    private static Integer sendCapped(List<Messaging.SingleEmailMessage> mails) {
        if (mails == null || mails.isEmpty()) {
            return 0;
        }
        Integer emailRest = Limits.getLimitEmailInvocations()
            - Limits.getEmailInvocations();
        if (emailRest <= 0) {
            return 0;
        }
        Integer upper = Math.min(mails.size(), emailRest);
        List<Messaging.SingleEmailMessage> capped =
            new List<Messaging.SingleEmailMessage>();
        for (Integer i = 0; i < upper; i++) {
            capped.add(mails.get(i));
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