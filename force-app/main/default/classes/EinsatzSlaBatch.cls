/**
 * SCRUM-565: Naechtlicher SLA-/Warn-Batch (Design-Komponente 4 + O1).
 *
 * Batch-Shape EXAKT Haus CaseReminderBatch (SCRUM-436/388, verifiziert):
 *  - Database.Batchable<SObject> + Database.Stateful, QueryLocator ueber den
 *    relevanten Bestand, 200er-Chunks, 1 Bulk-DML pro Chunk.
 *  - `now` per @TestVisible-Konstruktor injizierbar (deterministische Tests).
 *  - Idempotenz ueber die drei System-Flags (Erinnerung/Eskalation/
 *    Qualifikations-Warnung) - zweiter Lauf ohne Datenaenderung toucht 0.
 *
 * Regeln (Design):
 *  - Erinnerung (einmalig): Techniker__c = null AND Status nicht final AND
 *    "naechster Arbeitstag == SLA_Endtermin__c" -> Mail an Disposition-
 *    +Serviceleitung-Holder, Flag Erinnerung_Disposition_Gesendet__c.
 *  - Eskalation (einmalig): today > SLA_Endtermin__c AND Status nicht final
 *    -> Mail an Serviceleitung-Holder, Flag Eskalation_Leitung_Gesendet__c.
 *  - O1 30-Tage-Qualifikations-Warnung (mitlaufend, KEIN zweiter Job):
 *    Status IN (Geplant, In_Einsatz) AND Techniker gesetzt AND es gibt eine
 *    Qualifikation des Technikers mit Match auf Qualifikation_Benoetigt__c,
 *    deren Gueltig_Bis__c VOR dem Einsatztag liegt AND (Gueltig_Bis - heute)
 *    <= 30 Kalendertage -> Mail an Disposition-Holder mit Liste der
 *    betroffenen Einsaetze, Flag Qualifikations_Warnung_Gesendet__c.
 *
 * Haus 436 (gemessen): `without sharing` umgeht NICHT FLS - Flag-Write-
 * Rechte laufen ueber SCRUM565_Einsatz_System-PS (Zuweisung = Org-Step an
 * beide Org-User). PS-Holder-Query ueber Join-Feld PermissionSet.Name
 * (NICHT PermissionSetName).
 *
 * Versand Haus-Shape (RealignmentNotify): je Message ein "To"-Feld,
 * getEmailInvocations()-Check vor jedem sendEmail, ≤10 Messages je Aufruf.
 * PS-Holder-Emails werden in start() EINMAL geladen und als Stateful
 * zwischen den Chunks carried (0 SOQL pro Chunk fuer Empfaenger).
 */
public without sharing class EinsatzSlaBatch
        implements Database.Batchable<SObject>, Database.Stateful {

    public static final Integer DEFAULT_BATCH_SIZE = 200;
    /** O1-Warnfrist in KALENDERTAGEN (PO: "30 Tage vorher"). */
    public static final Integer WARNFRIST_TAGE = 30;

    private static final String PS_DISPOSITION = 'SCRUM565_Einsatz_Disposition';
    private static final String PS_SERVICELEITUNG = 'SCRUM565_Einsatz_Serviceleitung';

    private final DateTime asOf;
    private final Integer batchSize;

    // Stateful: werden zwischen den Chunk-Transaktionen serialisiert.
    private Map<String, List<String>> holderEmailsByPs = null;
    private Map<Id, List<Techniker_Qualifikation__c>> qualsByTech = null;

    private Integer reminded;
    private Integer escalated;
    private Integer warned;
    private Integer processed;

    // Mail-Intents, in finish() gesammelt versendet (eine Message je
    // Empfaenger-Gruppe je Chunk-Kategorie - Aggregation gegen Limits).
    private List<MailIntent> mailIntents = null;

    public class MailIntent {
        @TestVisible public List<String> toAddresses;
        @TestVisible public String subject;
        @TestVisible public String body;
        public MailIntent(List<String> toAddresses, String subject, String body) {
            this.toAddresses = toAddresses;
            this.subject = subject;
            this.body = body;
        }
    }

    public EinsatzSlaBatch() {
        this(System.now(), DEFAULT_BATCH_SIZE);
    }

    @TestVisible
    public EinsatzSlaBatch(DateTime asOf, Integer batchSize) {
        this.asOf      = (asOf == null)      ? System.now() : asOf;
        this.batchSize = (batchSize == null) ? DEFAULT_BATCH_SIZE : batchSize;
        this.reminded  = 0;
        this.escalated = 0;
        this.warned    = 0;
        this.processed = 0;
        this.mailIntents = new List<MailIntent>();
    }

    @TestVisible public Integer getReminded()   { return reminded; }
    @TestVisible public Integer getEscalated()  { return escalated; }
    @TestVisible public Integer getWarned()     { return warned; }
    @TestVisible public Integer getProcessed()  { return processed; }
    @TestVisible public List<MailIntent> getMailIntents() { return mailIntents; }
    @TestVisible public Integer getBatchSize()  { return batchSize; }

    public Database.QueryLocator start(Database.BatchableContext ctx) {
        // Empfaenger-Emails EINMAL je Job-Lauf laden (Stateful, 0 SOQL/Chunk).
        holderEmailsByPs = loadHolderEmails();
        return Database.getQueryLocator(
            'SELECT Id, Status__c, Techniker__c, Kunde__c, Start_Zeitpunkt__c, ' +
            'SLA_Endtermin__c, Qualifikation_Benoetigt__c, Dringlichkeit__c, ' +
            'Erinnerung_Disposition_Gesendet__c, Eskalation_Leitung_Gesendet__c, ' +
            'Qualifikations_Warnung_Gesendet__c ' +
            'FROM Einsatz__c ' +
            'WHERE Status__c NOT IN (\'' + EinsatzHandler.ST_ABGESCHLOSSEN + '\', ' +
            '\'' + EinsatzHandler.ST_ABGESAGT + '\')');
    }

    public void execute(Database.BatchableContext ctx, List<SObject> scope) {
        List<Einsatz__c> rows = castRows(scope);
        Date heute = EinsatzHandler.localDate(asOf);

        List<Einsatz__c> zuFlaggen = new List<Einsatz__c>();
        List<String> rememberIds = new List<String>();
        List<String> escalateIds = new List<String>();
        List<String> warnIds = new List<String>();

        for (Einsatz__c e : rows) {
            processed++;
            boolean relevant = false;

            // Erinnerung: kein Techniker, Faelligkeit = naechster Arbeitstag
            // ist der SLA-Endtermin, Flag noch nicht gesetzt.
            if (e.Techniker__c == null && e.SLA_Endtermin__c != null
                && e.Erinnerung_Disposition_Gesendet__c != true
                && naechsterArbeitstag(heute) == e.SLA_Endtermin__c) {
                e.Erinnerung_Disposition_Gesendet__c = true;
                relevant = true;
                reminded++;
                rememberIds.add(e.Id);
            }

            // Eskalation: SLA-Endtermin ueberschritten, Flag nicht gesetzt.
            if (e.SLA_Endtermin__c != null
                && e.Eskalation_Leitung_Gesendet__c != true
                && heute > e.SLA_Endtermin__c) {
                e.Eskalation_Leitung_Gesendet__c = true;
                relevant = true;
                escalated++;
                escalateIds.add(e.Id);
            }

            // O1: Qualifikation laeuft VOR dem Einsatztag ab und die
            // Certifikat-Gueltigkeit endet innerhalb der 30-Tage-Frist.
            if (relevantO1Kandidat(e) && e.Qualifikations_Warnung_Gesendet__c != true
                && heute != null) {
                if (qualifikations_warnung_zutreffend(e, heute)) {
                    e.Qualifikations_Warnung_Gesendet__c = true;
                    relevant = true;
                    warned++;
                    warnIds.add(e.Id);
                }
            }

            if (relevant) { zuFlaggen.add(e); }
        }

        if (!zuFlaggen.isEmpty()) {
            // 1 Bulk-DML je Chunk (Haus 436). Flags sind System-Felder -
            // FLS ueber System-PS (Org-Step); ohne sharing keine Befreiung.
            Database.update(zuFlaggen, false);
        }

        // Mail-Intents aggregieren (je Kategorie EINE Message je Empfaenger-
        // gruppe je Chunk - keine Mail pro Rekord).
        if (!rememberIds.isEmpty()) {
            mailIntents.add(new MailIntent(
                combineEmails(new List<String>{PS_DISPOSITION, PS_SERVICELEITUNG}),
                'SCRUM-565: SLA-Gefahr - Einsatz ohne Techniker',
                bodyMitIds('Folgende Einsaetze haben keinen Techniker, der SLA-'
                    + 'Endtermin rueckt am naechsten Arbeitstag naeher:',
                    rememberIds)));
        }
        if (!escalateIds.isEmpty()) {
            mailIntents.add(new MailIntent(
                holderEmails(PS_SERVICELEITUNG),
                'SCRUM-565: SLA-VERISST - Eskalation an die Serviceleitung',
                bodyMitIds('Folgende Einsaetze haben ihren SLA-Endtermin '
                    + 'ueberschritten:', escalateIds)));
        }
        if (!warnIds.isEmpty()) {
            mailIntents.add(new MailIntent(
                holderEmails(PS_DISPOSITION),
                'SCRUM-565: Qualifikation laueft vor geplantes Einsatzdatum ab',
                bodyMitIds('Folgende geplante Einsaetze benoetigen eine Qualifikation, '
                    + 'deren Zertifikat vor dem Einsatztag ablaeuft (Warnfrist 30 Tage):',
                    warnIds)));
        }
    }

    public void finish(Database.BatchableContext ctx) {
        Integer gesendet = sendCapped(mailIntents);
        System.debug('EinsatzSlaBatch: processed=' + processed
                     + ' reminded=' + reminded
                     + ' escalated=' + escalated
                     + ' warned=' + warned
                     + ' mailsSent=' + gesendet
                     + ' batchSize=' + batchSize);
    }

    // ============================================================ HELPERS

    private static List<Einsatz__c> castRows(List<SObject> scope) {
        List<Einsatz__c> rows = new List<Einsatz__c>();
        for (SObject o : scope) { rows.add((Einsatz__c) o); }
        return rows;
    }

    /** Empfaenger-Emails je PS-Name - EINMAL je Job (start(), Stateful). */
    private Map<String, List<String>> loadHolderEmails() {
        Map<String, List<String>> result = new Map<String, List<String>>();
        result.put(PS_DISPOSITION, new List<String>());
        result.put(PS_SERVICELEITUNG, new List<String>());
        // Join-Feld PermissionSet.Name (Design-Komponente 4: NICHT
        // PermissionSetName). IsActive-Filter: inaktive Holder werden
        // nicht bedient.
        for (PermissionSetAssignment p : [
                SELECT AssigneeId, PermissionSet.Name, Assignee.Name,
                       Assignee.Email, Assignee.IsActive
                FROM PermissionSetAssignment
                WHERE PermissionSet.Name IN (:PS_DISPOSITION, :PS_SERVICELEITUNG)
                  AND Assignee.IsActive = true]) {
            if (p.Assignee.Email != null && result.containsKey(p.PermissionSet.Name)) {
                if (!result.get(p.PermissionSet.Name).contains(p.Assignee.Email)) {
                    result.get(p.PermissionSet.Name).add(p.Assignee.Email);
                }
            }
        }
        return result;
    }

    private List<String> holderEmails(String psName) {
        if (holderEmailsByPs == null) { holderEmailsByPs = loadHolderEmails(); }
        List<String> emails = holderEmailsByPs.get(psName);
        return (emails != null) ? emails : new List<String>();
    }

    // Varargs ('String...') unterstuetzt Apex NICHT (compile-gemessen
    // 25.12.2026) — Liste statt dessen.
    private List<String> combineEmails(List<String> psNames) {
        Set<String> combined = new Set<String>();
        for (String n : psNames) { combined.addAll(holderEmails(n)); }
        return new List<String>(combined);
    }

    /** Naechster Arbeitstag NACH heute (Mo-Fr abzueglich Feiertag__c, O2). */
    private static Date naechsterArbeitstag(Date von) {
        Date d = von.addDays(1);
        Integer schutz = 0;
        while (!RecallDeadlineService.isWorkingDay(d) && schutz < 10) {
            d = d.addDays(1);
            schutz++;
        }
        return d;
    }

    private boolean relevantO1Kandidat(Einsatz__c e) {
        return e.Techniker__c != null
            && e.Status__c != null
            && (e.Status__c == EinsatzHandler.ST_GEPLANT
                || e.Status__c == EinsatzHandler.ST_IN_EINSATZ)
            && !String.isBlank(e.Qualifikation_Benoetigt__c)
            && e.Start_Zeitpunkt__c != null;
    }

    /**
     * O1-Bedingung (Design, woertlich): es gibt eine Qualifikation des
     * Technikers mit Match auf Qualifikation_Benoetigt__c, deren
     * Gueltig_Bis__c VOR dem Einsatztag liegt UND (Gueltig_Bis - heute)
     * <= 30 Kalendertage. Match: trim + case-insensitive (D2).
     */
    private boolean qualifikations_warnung_zutreffend(Einsatz__c e, Date heute) {
        if (qualsByTech == null) {
            qualsByTech = new Map<Id, List<Techniker_Qualifikation__c>>();
            for (Techniker_Qualifikation__c q : [
                    SELECT Techniker__c, Qualifikation__c, Gueltig_Bis__c
                    FROM Techniker_Qualifikation__c]) {
                if (!qualsByTech.containsKey(q.Techniker__c)) {
                    qualsByTech.put(q.Techniker__c,
                        new List<Techniker_Qualifikation__c>());
                }
                qualsByTech.get(q.Techniker__c).add(q);
            }
        }
        List<Techniker_Qualifikation__c> quals = qualsByTech.get(e.Techniker__c);
        if (quals == null) { return false; }
        Date einsatzTag = EinsatzHandler.localDate(e.Start_Zeitpunkt__c);
        if (einsatzTag == null) { return false; }
        String ziel = e.Qualifikation_Benoetigt__c.trim();
        for (Techniker_Qualifikation__c q : quals) {
            if (q.Qualifikation__c == null || q.Gueltig_Bis__c == null) { continue; }
            if (!q.Qualifikation__c.trim().equalsIgnoreCase(ziel)) { continue; }
            if (q.Gueltig_Bis__c < einsatzTag
                && q.Gueltig_Bis__c.daysBetween(heute) <= WARNFRIST_TAGE) {
                return true;
            }
        }
        return false;
    }

    private static String bodyMitIds(String headline, List<String> ids) {
        // StringBuilder existiert in Apex NICHT (compile-gemessen
        // 25.12.2026 + Haus CustomerDuplicateService): Token sammeln, joinen.
        List<String> body = new List<String>();
        body.add(headline + '\n');
        for (String id : ids) {
            body.add('- https://lightning.example.com/' + id + '\n');
        }
        body.add('\nSCRUM-565 Einsatzplanung (automatische Meldung).');
        return String.join(body, '');
    }

    /**
     * Versand Haus-Shape (RealignmentNotify/CampaignOverBudgetNotifier):
     *getEmailInvocations()-Check vor dem Versand, ≤10 Messages je
     * sendEmail-Aufruf, kein Hard-Fail bei erschoepftem Limit.
     */
    @TestVisible
    private static Integer sendCapped(List<MailIntent> intents) {
        if (intents == null || intents.isEmpty()) { return 0; }
        Integer emailRest = Limits.getLimitEmailInvocations()
            - Limits.getEmailInvocations();
        if (emailRest <= 0) { return 0; }
        Integer gesendet = 0;
        Integer offset = 0;
        while (offset < intents.size() && gesendet < emailRest) {
            List<Messaging.SingleEmailMessage> capped =
                new List<Messaging.SingleEmailMessage>();
            Integer upper = Math.min(offset + 10,
                Math.min(intents.size(), offset + (emailRest - gesendet)));
            for (Integer i = offset; i < upper; i++) {
                MailIntent mi = intents.get(i);
                if (mi.toAddresses == null || mi.toAddresses.isEmpty()) { continue; }
                Messaging.SingleEmailMessage m = new Messaging.SingleEmailMessage();
                m.setToAddresses(mi.toAddresses);
                m.setSubject(mi.subject);
                m.setPlainTextBody(mi.body);
                capped.add(m);
            }
            offset = upper;
            if (capped.isEmpty()) { continue; }
            Messaging.SendEmailResult[] res = Messaging.sendEmail(capped);
            for (Messaging.SendEmailResult r : res) {
                if (r != null && r.isSuccess()) { gesendet++; }
            }
        }
        return gesendet;
    }
}
