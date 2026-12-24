/**
 * [SCRUM-555] ReferenzEscalationBatch + ReferenzErneuerungBatch — getrennte
 * Klassen (Haus 509/550: je Batch eine Klasse), Chunk 50 via
 * Database.executeBatch(batch, 50) im Scheduler. CRON-Eintraege sind
 * LAUFZEIT (System.schedule in der Org), keine Metadata.
 *
 * Eskalation (AC6): Kandidaten Status='Offen', Eskaliert_Am__c=null,
 * >= 3 Werktage seit CreatedDate (workingDaysSince, Mo–Fr) → Mail an die
 * Teamleitung (Aufloesung ADR-3: Mapping → ManagerId → Fallback
 * Requester-Mail mit Hinweis), Share-Zeile an TL, Eskaliert_Am__c=NOW().
 * Chunk-Verhalten: eine Mapping-SOQL pro Chunk (Maps), Mail maximal je
 * Anfrage lifetime (Eskaliert_Am__c-Gate).
 *
 * Erneuerung (AC2): Accounts Ist_Referenzkunde=true, Gueltig-bis < heute,
 * Erneuerungs-Merkmal=null → Mail an Owner (&quot;Kunde erneut fragen&quot;),
 * Merkmal setzen. Reset bei Erneuerung ueber AccountReferenzTrigger.
 */
global with sharing class ReferenzEscalationBatch implements Database.Batchable<SObject>, Database.Stateful {

    @testVisible public static Integer chunkCount = 0;
    @testVisible public static Integer mailCount = 0;

    global Database.QueryLocator start(Database.BatchableContext bc) {
        return Database.getQueryLocator([
            SELECT Id, Name, CreatedDate, OwnerId, Account__c, Opportunity__c, Status__c
            FROM Referenzanfrage__c
            WHERE Status__c = 'Offen' AND Eskaliert_Am__c = null
        ]);
    }

    global void execute(Database.BatchableContext bc, List<SObject> scope) {
        chunkCount++;
        List<Referenzanfrage__c> candidates = new List<Referenzanfrage__c>();
        for (SObject s : scope) {
            Referenzanfrage__c r = (Referenzanfrage__c) s;
            if (ReferenzanfrageService.workingDaysSince(r.CreatedDate)
                    >= ReferenzanfrageService.ESCALATION_WORKING_DAYS) {
                candidates.add(r);
            }
        }
        if (candidates.isEmpty()) { return; }

        // Eine SOQL je sObject-Typ pro Chunk (Maps statt Loops)
        Set<Id> accountIds = new Set<Id>();
        Set<Id> oppIds = new Set<Id>();
        Set<Id> ownerIds = new Set<Id>();
        for (Referenzanfrage__c r : candidates) {
            accountIds.add(r.Account__c);
            oppIds.add(r.Opportunity__c);
            ownerIds.add(r.OwnerId);
        }
        Map<Id, Account> accounts = new Map<Id, Account>(
            [SELECT Id, Name, OwnerId FROM Account WHERE Id IN :accountIds]);
        Map<Id, Opportunity> opps = new Map<Id, Opportunity>(
            [SELECT Id, Name FROM Opportunity WHERE Id IN :oppIds]);
        // ADR-3: Mapping eine SOQL pro Chunk (im Service gecacht pro Transaktion)
        Set<Id> tlCandidateIds = new Set<Id>();
        for (Account a : accounts.values()) { tlCandidateIds.add(a.OwnerId); }
        Map<Id, Id> ownerToTl = ReferenzanfrageService.resolveTeamLeads(tlCandidateIds);

        List<Referenzanfrage__c> toUpdate = new List<Referenzanfrage__c>();
        List<Referenzanfrage__Share> shares = new List<Referenzanfrage__Share>();
        List<ReferenzanfrageService.MailPayload> mails =
                new List<ReferenzanfrageService.MailPayload>();

        for (Referenzanfrage__c r : candidates) {
            r.Eskaliert_Am__c = DateTime.now();
            toUpdate.add(r);
            Account a = accounts.get(r.Account__c);
            Opportunity o = opps.get(r.Opportunity__c);
            String line = ReferenzanfrageService.noticeLine(r, a, o);
            Id tl = (a != null) ? ownerToTl.get(a.OwnerId) : null;
            if (tl != null) {
                // Share an TL (Probe-Punkt: Batch-Schreibpfad, SYSTEM_MODE wie
                // Haus 509 RB-3; allOrNone=false laesst Duplikate durch)
                shares.add(ReferenzanfrageService.buildShare(r, tl, 'Read'));
                mails.add(new ReferenzanfrageService.MailPayload(tl,
                    'Eskalation: Referenzanfrage ohne Entscheidung (' + r.Name + ')',
                    'Seit 3 Werktagen ohne Entscheidung — du als Teamleitung bist gefragt:\n\n• ' + line));
            } else {
                // O-4/ADR-3-Fallback: kein TL gemappt → Hinweis an den
                // anfragenden Rep (kein stiller Skip)
                if (r.OwnerId != null) {
                    mails.add(new ReferenzanfrageService.MailPayload(r.OwnerId,
                        'Eskalation nicht moeglich: keine Teamleitung gemappt (' + r.Name + ')',
                        'Die Anfrage seit 3 Werktagen offen, aber fuer den Kontoinhaber ist keine '
                        + 'Teamleitung gemappt (DiscountApprovalManager) und kein Manager hinterlegt:\n\n• ' + line
                        + '\nBitte Kontoinhaber direktansprechen oder das Mapping pflegen.'));
                }
            }
        }

        if (!toUpdate.isEmpty()) {
            Database.update(toUpdate, false, System.AccessLevel.SYSTEM_MODE);
        }
        ReferenzanfrageService.insertShares(shares);
        // ADR-8: Batch-Pfad mailt INLINE (kein Queueable im Batch)
        ReferenzanfrageNotify.sendAll(mails);
        mailCount += mails.size();
    }

    global void finish(Database.BatchableContext bc) { }
}