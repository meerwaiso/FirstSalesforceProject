/**
 * [SCRUM-520] Nightly Renewal-Rebuilder — Vollrecompute für auslaufende Verträge.
 *
 * Haus-Pattern SCRUM-417 (OpenOpportunityHistoryRebuilder.run(), statisch,
 * ohne Batch — Datenmenge 42 Won-Deals von 181 Opportunities, Befund B5).
 * Ein Lauf erfüllt: AC1 (Anlegen), AC2 (Idempotenz über Renewal_Source__c-Dedup),
 * AC3 (Datums-Sync incl. Task), AC4 (Kandidaten-Filter schließt non-Closed-Won
 * aus — es gibt in der Org keinen 'Cancelled'-Stage, Befund B2), AC6 (erster Lauf
 * erfasst Bestandsfälle).
 *
 * Fenster-Logik (Wichtig für die Review): Das 90-Tage-Fenster begrenzt nur die
 * ANLAGE neuer Renewals (AC1: "contract end date within 90 days"). Der SYNC
 * vorhandener Renewals (Schritt 5, Design-Wortlaut: "für JEDE vorhandene
 * Renewal, deren Original Contract_End_Date__c geändert hat") läuft über ALLE
 * Renewals — sonst hingeschriebene Datumsänderungen (z.B. +30 -> +120, raus aus
 * dem Fenster) würden den Spiegel der Renewal nie erreichen und AC3 verletzen.
 *
 * FLS (Befund B11 / 505-Korrektur): Mechanismus-DML/SOQL läuft im FLS-Kontext des
 * laufenden Users -> der Scheduler-User braucht SCRUM520_Renewal_Write.
 * Sharing: "with sharing" (Design) — der Scheduler-User braucht Sicht auf alle
 * Won-Deals (View All / admin), sonst verarbeitet der Lauf nur einen Teil.
 * KEIN Trigger auf Opportunity (ADR-2) — nur dieser Pfad schreibt Mechanismus-Felder.
 *
 * CRON-Org-Schritt (Scheduled Jobs sind KEINE Metadata, House-Befund 417):
 *   System.schedule('SCRUM-520 Renewal', '0 30 3 * * ?', new SCRUM520RenewalScheduler());
 * OHNE diesen Schritt ist der Code deployed, läuft aber NIE. → @devops-agent (B7).
 *
 * @author developer-agent
 * @date 2026-12-09
 */
public with sharing class SCRUM520RenewalRebuilder {

    /** AC1-Fenster: Vertragsende heute bis +90 Tage (Wortlaut „within 90 days"). */
    public static final Integer WINDOW_DAYS = 90;

    /** Erster Pipeline-Stage für neue Renewals (gemessen existiert, Befund B2). */
    private static final String RENEWAL_STAGE = 'Prospecting';

    public static void run() {

        Date today = Date.today();
        Date horizon = today.addDays(WINDOW_DAYS);

        // ---- Step 1: Anlage-Kandidaten (1 SOQL, bulk-safe) ------------------
        // AC1/AC4/AC6: Won-Deals (non-Closed-Won ist per IsWon ausgeschlossen),
        // Vertragsende im Fenster [heute, heute+90], selbst noch keine Renewal.
        List<Opportunity> candidates = [
            SELECT Id, Name, AccountId, Account.Name, OwnerId, Amount,
                   Contract_End_Date__c
            FROM Opportunity
            WHERE IsWon = true
              AND Is_Renewal__c = false
              AND Contract_End_Date__c != null
              AND Contract_End_Date__c >= :today
              AND Contract_End_Date__c <= :horizon
        ];

        // ---- Step 2: ALLE vorhandenen Renewals nachziehen (1 SOQL) -----------
        // Dedup AC2: Kandidat mit vorhandener Renewal wird NICHT erneut angelegt.
        // Sync-Scope AC3: bewusst NICHT auf Kandidaten beschränkt, damit auch
        // Renewals gesynct werden, deren Original aus dem 90-Tage-Fenster
        // herausgewandert ist (Design Schritt 5: "jede vorhandene Renewal").
        Map<Id, Opportunity> renewalBySource = new Map<Id, Opportunity>();
        for (Opportunity r : [
            SELECT Id, Name, AccountId, OwnerId, Amount, StageName, CloseDate,
                   Contract_End_Date__c, Renewal_Source__c, Is_Renewal__c
            FROM Opportunity
            WHERE Is_Renewal__c = true
              AND Renewal_Source__c != null
        ]) {
            renewalBySource.put(r.Renewal_Source__c, r);
        }

        // ---- Step 3: neue Renewals anlegen (1 Bulk-Insert, AC1) --------------
        List<Opportunity> newRenewals = new List<Opportunity>();
        Map<Id, Opportunity> candidateById = new Map<Id, Opportunity>(candidates);
        for (Opportunity c : candidates) {
            if (renewalBySource.containsKey(c.Id)) {
                continue; // AC2: exakt eine Renewal pro Original-Deal
            }
            newRenewals.add(new Opportunity(
                Name = 'Renewal: ' + c.Name,
                AccountId = c.AccountId,
                OwnerId = c.OwnerId,
                Amount = c.Amount,
                StageName = RENEWAL_STAGE,
                // CloseDate ist auf Opportunity ein Pflichtfeld; die Renewal soll
                // mit dem Vertragsende abgeschlossen sein (Design-Lücke, hier gefüllt).
                CloseDate = c.Contract_End_Date__c,
                Contract_End_Date__c = c.Contract_End_Date__c, // Spiegel, ADR-3
                Renewal_Source__c = c.Id,
                Is_Renewal__c = true
            ));
        }
        if (!newRenewals.isEmpty()) {
            insert newRenewals;
            for (Opportunity r : newRenewals) {
                renewalBySource.put(r.Renewal_Source__c, r);
            }
        }

        // ---- Step 4: Anruf-Tasks (1 Query + 1 Bulk-Insert, AC1) -------------
        // B3: Task.WhatId unterstützt Opportunity; Task.AccountId ist nicht
        // createable (wird aus WhatId abgeleitet). Dedup: nur fehlende anlegen.
        Set<Id> renewalIds = new Set<Id>();
        for (Opportunity r : renewalBySource.values()) {
            renewalIds.add(r.Id);
        }
        Map<Id, Task> taskByRenewal = new Map<Id, Task>();
        if (!renewalIds.isEmpty()) {
            for (Task t : [
                SELECT Id, WhatId, ActivityDate, OwnerId, Status, Subject
                FROM Task
                WHERE WhatId IN :renewalIds
            ]) {
                taskByRenewal.put(t.WhatId, t);
            }
        }

        // ---- Step 5: Sync bei Datumsänderung (AC2/AC3) ----------------------
        // Originale aller Renewals holen (1 SOQL) — nicht nur die Kandidaten,
        // damit auch aus dem Fenster gewanderte Datumsänderungen ankommen.
        Set<Id> sourceIds = renewalBySource.keySet();
        Map<Id, Opportunity> originalById = new Map<Id, Opportunity>();
        if (!sourceIds.isEmpty()) {
            for (Opportunity o : [
                SELECT Id, Name, AccountId, Account.Name, OwnerId, Contract_End_Date__c
                FROM Opportunity
                WHERE Id IN :sourceIds
            ]) {
                originalById.put(o.Id, o);
            }
        }

        List<Task> newTasks = new List<Task>();
        List<Opportunity> renewalsToUpdate = new List<Opportunity>();
        List<Task> tasksToUpdate = new List<Task>();
        for (Opportunity r : renewalBySource.values()) {
            Opportunity orig = originalById.get(r.Renewal_Source__c);

            // 5a: Task fehlt komplett -> Anruf-Task anlegen (AC1).
            if (!taskByRenewal.containsKey(r.Id) && orig != null) {
                String accountName = (orig.AccountId != null && orig.Account != null
                                      && orig.Account.Name != null)
                                     ? orig.Account.Name
                                     : orig.Name;
                newTasks.add(new Task(
                    OwnerId = r.OwnerId,
                    WhatId = r.Id,
                    ActivityDate = r.Contract_End_Date__c,
                    Status = 'Not Started',
                    Subject = 'Renewal-Anruf: ' + accountName
                ));
            }

            // 5b: Original-Datum != Spiegel -> Renewal + Task nachziehen (AC3).
            //     Updates über FRESH sObjects (Id + geschriebenenes Feld) —
            //     Haus-Befund SCRUM-459: ein Update schreibt sonst jeden
            //     gecachten Wert neu, einer davon nicht schreibbar.
            if (orig != null && orig.Contract_End_Date__c != r.Contract_End_Date__c) {
                renewalsToUpdate.add(new Opportunity(
                    Id = r.Id,
                    Contract_End_Date__c = orig.Contract_End_Date__c
                ));
                Task t = taskByRenewal.get(r.Id);
                if (t != null && t.ActivityDate != orig.Contract_End_Date__c) {
                    tasksToUpdate.add(new Task(
                        Id = t.Id,
                        ActivityDate = orig.Contract_End_Date__c
                    ));
                }
            }
        }
        if (!newTasks.isEmpty()) {
            insert newTasks;
        }
        if (!renewalsToUpdate.isEmpty()) {
            update renewalsToUpdate;
        }
        if (!tasksToUpdate.isEmpty()) {
            update tasksToUpdate;
        }

        // ---- Step 6 (AC4): implizit über den Kandidaten-Filter ---------------
        // IsWon = true schließt alle non-Closed-Won-Stages aus; ein vor der
        // Renewal-Erstellung stornierter Deal ist nie Kandidat.

        // ---- Step 7 (AC6): Steps 1-5 sind ein Vollrecompute ------------------
        // Der erste Lauf nach Go-Live erfasst alle bestehenden Verträge;
        // Idempotenz über Step 2 verhindert Duplikate bei jedem weiteren Lauf.
        // SOQL-Budget: 4 (Kandidaten, Renewals, Originale, Tasks) — im Design-Rahmen.
    }
}