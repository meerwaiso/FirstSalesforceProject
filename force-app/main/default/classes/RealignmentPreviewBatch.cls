/**
 * [SCRUM-547] Vorschau-Batch: materialisiert die betroffenen Kunden des Plans
 * als Realignment_Move__c-Zeilen (ADR-3: materialisierte Vorschau statt
 * Live-Berechnung — eine Zeile trägt Vorschau, Exclusion, Key-Account-
 * Entscheidung, Fehlerliste und Traceability).
 *
 * Population (D-3, PO-bestaetigt): alle Accounts, deren PLZ/Land auf eine
 * Zuordnungszeile des Plans trifft, deren Ziel-Owner ABWEICHT vom aktuellen
 * Owner. Kein Match oder bereits korrekter Owner -> keine Zeile.
 *
 * Re-Preview-Erhalt: bestehende Zeilen mit Status 'Ausgeschlossen' ODER
 * Decision__c != 'Offen' überleben (Match über Account__c; ihre Vorschau-
 * felder werden aktualisiert, Status/Decision bleiben). Zeilen ohne
 * Entscheidung, deren Kunde nicht mehr trifft, werden gelöscht. Alle
 * anderen werden auf 'Vorgesehen' zurückgebaut.
 *
 * Governor (Design §5): Scope 25. Pro Charge: 1 Mapping-SELECT, 1
 * Existing-Zeilen-SELECT, 3 Aggregate-SELECTs (Opp/Case/Task), 1-2 DML —
 * konstant je Charge, keine SOQL/DML im Loop.
 *
 * ohne sharing (Haus 410): die Vorschau zählt die vollständige Lage — der
 * auslösende Manager muss nicht selbst Read-Recht auf jeden Kunden haben.
 *
 * @author developer-agent
 * @date 2026-12-20
 */
global without sharing class RealignmentPreviewBatch
    implements Database.Batchable<SObject> {

    private final Id planId;

    global RealignmentPreviewBatch(Id planId) {
        this.planId = planId;
    }

    global Database.QueryLocator start(Database.BatchableContext bc) {
        // Bewusst wie designt: Population über BillingPostalCode != null.
        // Kunden NUR mit Land (ohne PLZ) erreicht die Länder-first-Regel so
        // nicht — im Test-Org/Prod ist BillingPostalCode der gepflegte Pfad;
        // die Lücke ist im Handoff-Kommentar benannt (Architect-Entscheidung).
        return Database.getQueryLocator([
            SELECT Id, Name, OwnerId, BillingPostalCode, BillingCountry,
                   Is_Key_Account__c
            FROM Account
            WHERE BillingPostalCode != null
        ]);
    }

    global void execute(Database.BatchableContext bc, List<SObject> scope) {
        if (scope == null || scope.isEmpty()) {
            return;
        }
        List<Realignment_Mapping__c> rows = [
            SELECT Id, Region_Name__c, Countries__c, Postal_Prefixes__c,
                   Target_Owner__c
            FROM Realignment_Mapping__c
            WHERE Realignment__c = :planId
        ];

        // Kunde -> Ziel-Owner + Zählstände, nur für treffende Accounts.
        Map<Id, Account> matched = new Map<Id, Account>();
        Map<Id, Id> targetByAccount = new Map<Id, Id>();
        for (SObject so : scope) {
            Account acc = (Account) so;
            Id target = RealignmentService.resolveTargetOwner(acc, rows);
            if (target == null || target == acc.OwnerId) {
                continue; // kein Match oder bereits korrekter Owner
            }
            matched.put(acc.Id, acc);
            targetByAccount.put(acc.Id, target);
        }

        // 3 Aggregate je Charge (keine SOQL im Loop). Task hat kein AccountId
        // — die Was-Beziehung läuft über WhatId. Leer => leere Maps.
        Map<Id, Integer> openOpps = new Map<Id, Integer>();
        Map<Id, Integer> openCases = new Map<Id, Integer>();
        Map<Id, Integer> openTasks = new Map<Id, Integer>();
        if (!matched.isEmpty()) {
            List<Id> accountIds = new List<Id>(matched.keySet());
            for (AggregateResult ar : [
                    SELECT AccountId accId, COUNT(Id) cnt
                    FROM Opportunity
                    WHERE AccountId IN :accountIds AND IsClosed = false
                    GROUP BY AccountId]) {
                openOpps.put((Id) ar.get('accId'), (Integer) ar.get('cnt'));
            }
            for (AggregateResult ar : [
                    SELECT AccountId accId, COUNT(Id) cnt
                    FROM Case
                    WHERE AccountId IN :accountIds AND IsClosed = false
                    GROUP BY AccountId]) {
                openCases.put((Id) ar.get('accId'), (Integer) ar.get('cnt'));
            }
            for (AggregateResult ar : [
                    SELECT WhatId accId, COUNT(Id) cnt
                    FROM Task
                    WHERE WhatId IN :accountIds AND IsClosed = false
                    GROUP BY WhatId]) {
                openTasks.put((Id) ar.get('accId'), (Integer) ar.get('cnt'));
            }
        }

        // Bestehende Zeilen des Plans (ein SELECT je Charge) — AUCH wenn
        // diese Charge nichts Treffendes hat: sonst überleben verwaiste
        // Zeilen (Kunde passt nicht mehr) für immer.
        Map<Id, Realignment_Move__c> existingByAccount =
            new Map<Id, Realignment_Move__c>();
        for (Realignment_Move__c row : [
                SELECT Id, Account__c, Status__c, Decision__c
                FROM Realignment_Move__c
                WHERE Realignment__c = :planId]) {
            if (row.Account__c != null) {
                existingByAccount.put(row.Account__c, row);
            }
        }

        List<Realignment_Move__c> toInsert = new List<Realignment_Move__c>();
        List<Realignment_Move__c> toUpdate = new List<Realignment_Move__c>();
        List<Realignment_Move__c> toDelete = new List<Realignment_Move__c>();

        for (Id accId : matched.keySet()) {
            Account acc = matched.get(accId);
            Realignment_Move__c existing = existingByAccount.remove(accId);
            if (existing != null) {
                // FRISCHES Teil-SObject statt Mutation der gequeryten
                // Instanz (Haus 459: update schreibt auch ungewählte Felder
                // als null — Final/Moved/Deputy würden verloren).
                Realignment_Move__c fresh = new Realignment_Move__c(
                    Id = existing.Id);
                applyPreviewFields(fresh, acc, targetByAccount.get(accId),
                    openOpps, openCases, openTasks);
                boolean survives = existing.Status__c == 'Ausgeschlossen'
                    || (existing.Decision__c != null
                        && existing.Decision__c != 'Offen');
                if (!survives) {
                    // Zurückbau auf 'Vorgesehen', Fehlerdetail raus;
                    // Status/Decision bleiben sonst wie (ausgewählt).
                    fresh.Status__c = 'Vorgesehen';
                    fresh.Error_Detail__c = null;
                }
                toUpdate.add(fresh);
                continue;
            }
            toInsert.add(new Realignment_Move__c(
                Realignment__c = planId,
                Account__c = accId,
                Previous_Owner__c = acc.OwnerId,
                Target_Owner__c = targetByAccount.get(accId),
                Open_Opportunities__c = countOf(openOpps, accId),
                Open_Cases__c = countOf(openCases, accId),
                Open_Tasks__c = countOf(openTasks, accId),
                Is_Key_Account__c = acc.Is_Key_Account__c,
                Decision__c = 'Offen',
                Status__c = 'Vorgesehen'
            ));
        }
        // Zeilen ohne Entscheidung, deren Kunde nicht mehr trifft: raus.
        // (Design: excludede/entschlossene Zeilen überleben den Re-Preview —
        // sie sind die Entscheidungs-Spur des Managers; nur unentschlossene
        // Waisenzeilen werden gelöscht.)
        for (Realignment_Move__c stale : existingByAccount.values()) {
            boolean survives = stale.Status__c == 'Ausgeschlossen'
                || (stale.Decision__c != null && stale.Decision__c != 'Offen');
            if (!survives) {
                toDelete.add(stale);
            }
        }

        if (!toDelete.isEmpty()) {
            delete toDelete;
        }
        if (!toUpdate.isEmpty()) {
            update toUpdate;
        }
        if (!toInsert.isEmpty()) {
            insert toInsert;
        }
        System.debug('SCRUM-547 PREVIEW plan ' + planId + ': '
            + toInsert.size() + ' neu, ' + toUpdate.size()
            + ' aktualisiert, ' + toDelete.size() + ' gelöscht');
    }

    global void finish(Database.BatchableContext bc) {
        // nichts zu rollen — der Plan bleibt 'Entwurf'; die Freigabe macht
        // der Manager, die Ausführung der Scheduler.
    }

    private static void applyPreviewFields(
        Realignment_Move__c row, Account acc, Id target,
        Map<Id, Integer> openOpps, Map<Id, Integer> openCases,
        Map<Id, Integer> openTasks) {
        row.Previous_Owner__c = acc.OwnerId;
        row.Target_Owner__c = target;
        row.Open_Opportunities__c = countOf(openOpps, acc.Id);
        row.Open_Cases__c = countOf(openCases, acc.Id);
        row.Open_Tasks__c = countOf(openTasks, acc.Id);
        row.Is_Key_Account__c = acc.Is_Key_Account__c;
    }

    private static Integer countOf(Map<Id, Integer> counts, Id accId) {
        return counts.containsKey(accId) ? counts.get(accId) : 0;
    }
}