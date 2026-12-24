/**
 * [SCRUM-561] Taeglicher Batch: ueberfällige Gutmachungs-Gesten -> EIN
 * FeedItem (Chatter) pro Owner mit Liste der ueberfaelligten Gesten + Links
 * (AC7, ADR-7: In-App-Erinnerung, keine E-Mail — House 436/390/445).
 *
 * Filter: Status__c = 'Zugesagt' AND Zusagedatum__c < TODAY() — die Formula
 * Ist_Ueberfaellig__c ist im SOQL-WHERE nicht indexierbar, daher explizit
 * (Design §3). TODAY() auf einem reinen Date-Feld ist zeitzonen-stabil; der
 * Date-vs-DateTime-Fall aus SCRUM-390 betrifft DateTime-Felder und gilt hier
 * nicht.
 *
 * Teamleiter-Sichtbarkeit (AC7, 2. Teil): KEIN zweiter Kanal — Teamleiter
 * sehen ueberfällige Gesten ueber die ListView Ueberfaellig und den
 * Monatsreport (Design §3, PO-Text verlangt Sichtbarkeit, nicht
 * Pflicht-Benachrichtigung).
 *
 * without sharing: deterministisch ueber den BESTAND, unabhaengig vom
 * Sharing des Scheduled-Users (house SCRUM-365/388/436).
 *
 * Deterministische Testbarkeit: `now` per @testVisible-Konstruktor
 * injizierbar (house CaseReminderBatch, SCRUM-436);
 * @testVisible-Zaehler fuer gesendete FeedItems.
 *
 * FeedItem-Insert fehlgeschlagen? Nie ein Save zurueckrollen — House
 * DiscountApprovalNotification/OpportunityOverdueNotification: try/catch um
 * den Insert, Debug-Ausgabe.
 *
 * @author developer-agent
 * @date 2026-12-24
 */
public without sharing class GoodwillReminderBatch
        implements Database.Batchable<SObject>, Database.Stateful {

    public static final Integer DEFAULT_BATCH_SIZE = 200;

    private final DateTime asOf;
    private Integer reminded;

    public GoodwillReminderBatch() {
        this(System.now());
    }

    @testVisible
    public GoodwillReminderBatch(DateTime asOf) {
        this.asOf    = (asOf == null) ? System.now() : asOf;
        this.reminded = 0;
    }

    @testVisible public Integer getReminded() { return reminded; }

    public Database.QueryLocator start(Database.BatchableContext ctx) {
        return Database.getQueryLocator(
            'SELECT Id, Name, OwnerId, Geste_Typ__c, Wert_Euro__c, Zusagedatum__c ' +
            'FROM Goodwill_Geste__c ' +
            'WHERE Status__c = \'Zugesagt\' AND Zusagedatum__c < TODAY');
    }

    public void execute(Database.BatchableContext ctx, List<SObject> scope) {
        // Pro Owner EIN FeedItem mit allen ueberfaelligen Gesten (Design §3).
        Map<Id, List<SObject>> byOwner = new Map<Id, List<SObject>>();
        for (SObject s : scope) {
            Goodwill_Geste__c g = (Goodwill_Geste__c) s;
            if (!byOwner.containsKey(g.OwnerId)) {
                byOwner.put(g.OwnerId, new List<SObject>());
            }
            byOwner.get(g.OwnerId).add(g);
        }

        String orgUrl;
        try {
            orgUrl = URL.getOrgDomainUrl().toExternalForm();
            if (orgUrl.endsWith('/')) {
                orgUrl = orgUrl.substring(0, orgUrl.length() - 1);
            }
        } catch (Exception e) {
            orgUrl = '';
        }

        for (Id ownerId : byOwner.keySet()) {
            List<SObject> gesten = byOwner.get(ownerId);
            String body = 'UEBERFAELLIGE GUTMACHUNGS-GESTE(N) — bitte erledigen oder beim Kunden nachziehen:';
            for (SObject s : gesten) {
                Goodwill_Geste__c g = (Goodwill_Geste__c) s;
                body += '\n\n• ' + g.Name + ' (' + g.Geste_Typ__c + ', '
                        + g.Wert_Euro__c + ' EUR, zugesagt bis ' + g.Zusagedatum__c + ')';
                if (orgUrl != '') {
                    body += '\n  ' + orgUrl + '/' + g.Id;
                }
            }
            try {
                FeedItem feedItem = new FeedItem(ParentId = ownerId, Body = body);
                insert feedItem;
                reminded++;
            } catch (Exception e) {
                System.debug('GoodwillReminderBatch: FeedItem fuer Owner '
                        + ownerId + ' fehlgeschlagen: ' + e.getMessage());
            }
        }
    }

    public void finish(Database.BatchableContext ctx) {
        System.debug('GoodwillReminderBatch: FeedItems gesendet=' + reminded);
    }
}