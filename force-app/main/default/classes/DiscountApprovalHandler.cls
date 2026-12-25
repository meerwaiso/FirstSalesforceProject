/**
 * [SCRUM-509] DiscountApprovalHandler — Trigger-Orchestrierung auf Opportunity.
 *
 * Ersetzt den SCRUM-445-Schwellwert (hartkodiert 15 %) durch die konfigurierbaren Policy-Bänder
 * (DiscountApprovalService) und den 445-Picklist-Entscheidungsweg durch Anträge + Controller.
 * Erhalten bleiben: Trigger-Kette, Opportunity-445-State-Felder (Discount_Approval__c,
 * Approval_Requested_On__c, Writeback-Felder), FeedItem-Benachrichtigung, alreadyClosed-Guard (AC13).
 *
 * before insert: Close-Won-Gate (ValRule No_Won_Without_Approval ist deaktiviert — eine
 *   ValRule-Formel kann keine Config lesen; der Hard Cap 25 % bleibt als ValRule aktiv).
 * before update: (a) Invalidierung bestehender Approved-Anträge (AC8), (b) Auto-Anlage fehlender
 *   Anträge (AC12 Bestands-Chancen), (c) Close-Won-Gate mit stufengerechter Meldung.
 * after insert: Auto-Anlage für neu angelegte Chancen über dem Schwellen (Id fehlt in before insert).
 *
 * Bulk: pro Trigger-Kontext je eine SOQL für Config/Bänder/Mapping/Delegation/LIC-Aggregate/
 * aktuelle Anträge; Request-, Entry- und Share-Inserts gesammelt (je ein DML-Satz);
 * eine enqueueJob pro Batch (Zähler @testVisible in DiscountApprovalService).
 */
public without sharing class DiscountApprovalHandler {

    /** before insert: Close-Won-Gate für Neu-Anlagen (der Antrag entsteht im after-insert-Pass). */
    public static void handleBeforeInsert(List<Opportunity> newRecords) {
        if (DiscountApprovalService.getConfig() == null) {
            // SCRUM-562 ADR-6 Config-Fallback: ohne 509-Config gilt mindestens
            // das Close-Won-Block fuer den Vertragsgate (addError mit
            // Vertragshinweis) — ein Auto-Antrag ist ohne Config nicht bildbar.
            for (Opportunity o : newRecords) {
                if (o.StageName == 'Closed Won' && DiscountApprovalService.contractGateAboveLevel(o)) {
                    o.addError('Chance cannot be closed as Won: the discount exceeds the agreed level '
                        + 'of the covering framework agreement.'
                        + DiscountApprovalService.contractGateHint(o));
                }
            }
            return;
        }
        for (Opportunity o : newRecords) {
            if (o.StageName == 'Closed Won' && DiscountApprovalService.needsApproval(o)) {
                o.addError('Chance cannot be closed as Won: the discount requires an approval. '
                    + 'Save the opportunity in an open stage first — the approval request is created '
                    + 'automatically and must be approved before Closed Won.');
            }
        }
    }

    /** after insert: Anträge für neue Chancen über dem Schwellen anlegen (Opportunity hat jetzt eine Id). */
    public static void handleAfterInsert(List<Opportunity> newRecords) {
        runRequestPass(newRecords, null);
    }

    /** before update: Invalidierung + Auto-Anlage + Close-Won-Gate. */
    public static void handleBeforeUpdate(List<Opportunity> newRecords, Map<Id, Opportunity> oldMap) {
        if (DiscountApprovalService.getConfig() == null) {
            // SCRUM-562 ADR-6 Config-Fallback: Close-Won-Block fuer den
            // Vertragsgate auch ohne Config (Won-Uebergänge pruefen).
            for (Opportunity o : newRecords) {
                Opportunity old = oldMap.get(o.Id);
                if (old != null && old.StageName != 'Closed Won' && o.StageName == 'Closed Won'
                    && DiscountApprovalService.contractGateAboveLevel(o)) {
                    o.addError('Chance cannot be closed as Won: the discount exceeds the agreed level '
                        + 'of the covering framework agreement.'
                        + DiscountApprovalService.contractGateHint(o));
                }
            }
            return;
        }
        deferStateUpdates = true;   // before-update: State-Updates in AFTER-Kontext (SELF_REFERENCE)
        Map<Id, Discount_Request__c> current = runRequestPass(newRecords, oldMap);
        deferStateUpdates = false;
        Set<Id> wonIds = new Set<Id>();
        for (Opportunity o : newRecords) {
            Opportunity old = oldMap.get(o.Id);
            if (old != null && old.StageName != 'Closed Won' && o.StageName == 'Closed Won') {
                wonIds.add(o.Id);
            }
        }
        if (wonIds.isEmpty()) { return; }
        // EIN Aggregate für alle Won-Übergängen (keine SOQL in Schleife, AC12)
        Map<Id, Integer> licCounts = DiscountApprovalService.loadLicCounts(wonIds);
        for (Opportunity o : newRecords) {
            if (!wonIds.contains(o.Id)) { continue; }
            String block = wonGateMessage(o, current.get(o.Id), licCounts);
            if (block != null) { o.addError(block); }
        }
    }

    /**
     * Ein Pass über alle Chancen: Invalidierung (AC8), Auto-Anlage fehlender Anträge,
     * 445-State-Felder pflegen. Gibt die (nach dem Pass gültige) aktuelle Anfrage je Chance
     * zurück — neu angelegte enthalten, invalidierte entfernt.
     */
    private static Map<Id, Discount_Request__c> runRequestPass(List<Opportunity> opps, Map<Id, Opportunity> oldMap) {
        Map<Id, Discount_Request__c> current = new Map<Id, Discount_Request__c>();
        Set<Id> oppIds = new Set<Id>();
        Set<Id> ownerIds = new Set<Id>();
        for (Opportunity o : opps) {
            oppIds.add(o.Id);
            if (o.OwnerId != null) { ownerIds.add(o.OwnerId); }
        }
        if (oppIds.isEmpty()) { return current; }

        Discount_Approval_Config__c cfg = DiscountApprovalService.getConfig();
        if (cfg == null) { return current; }

        // eine SOQL: aktuellste nicht-invalidierte Anfrage je Chance
        List<Id> oppIdList = new List<Id>(oppIds); // SCRUM-488: IN :Set wirft tmpVar1 in Testklassen
        for (Discount_Request__c r : [SELECT Id, Opportunity__c, Status__c, Current_Level__c, Current_Approver__c,
                                             Requested_By__c, Requested_Discount_Pct__c,
                                             Opportunity_Amount_Snapshot__c, Line_Item_Count_Snapshot__c, CreatedDate
                                      FROM Discount_Request__c
                                      WHERE Opportunity__c IN :oppIdList AND Status__c != 'Invalidated'
                                      ORDER BY CreatedDate DESC]) {
            if (!current.containsKey(r.Opportunity__c)) { current.put(r.Opportunity__c, r); }
        }
        Map<Id, Integer> licCounts = DiscountApprovalService.loadLicCounts(oppIds);
        Map<Id, Id> repToManager = DiscountApprovalService.loadMappings(ownerIds);
        Set<Id> baseApprovers = new Set<Id>();
        for (Id mgr : repToManager.values()) { baseApprovers.add(mgr); }
        if (cfg.Level2_Approver__c != null) { baseApprovers.add(cfg.Level2_Approver__c); }
        Map<Id, Discount_Delegation__c> delegations = DiscountApprovalService.loadActiveDelegations(baseApprovers);

        List<Discount_Request__c> toInsert = new List<Discount_Request__c>();
        List<Discount_Request__c> toUpdate = new List<Discount_Request__c>();
        List<Discount_Approval_Entry__c> entries = new List<Discount_Approval_Entry__c>();
        List<Discount_Request__Share> reqShares = new List<Discount_Request__Share>();
        List<Discount_Approval_Entry__Share> entryShares = new List<Discount_Approval_Entry__Share>();
        Map<Id, List<String>> notices = new Map<Id, List<String>>();
        Set<Id> oppsWithState = new Set<Id>();

        for (Opportunity o : opps) {
            Discount_Request__c r = current.get(o.Id);
            Integer lic = licCounts.containsKey(o.Id) ? licCounts.get(o.Id) : 0;

            // (a) Invalidierung (AC8)
            String reason = DiscountApprovalService.invalidationReason(r, o, cfg, lic);
            if (reason != null) {
                r.Status__c = 'Invalidated';
                toUpdate.add(r);
                Discount_Approval_Entry__c ie = DiscountApprovalService.buildEntry(r, 'Invalidated',
                    (oldMap == null) ? null : UserInfo.getUserId(), null, reason);
                ie.Request__c = r.Id;
                entries.add(ie);
                current.remove(o.Id);
                r = null;
                oppsWithState.add(o.Id);
            }

            // (b) Auto-Anlage (AC12 + 445-Regel): Rabatt über Schwellen ohne deckenden Antrag
            if (!DiscountApprovalService.needsApproval(o)) { continue; }
            if (r != null) {
                // Pending: läuft schon (Dauer abcreation); Rejected: nur bei erhöhtem Rabatt neu;
                // Approved ohne Deckung wurde oben invalidiert.
                if (r.Status__c == 'Rejected'
                    && o.Discount_in_Pct__c != null && r.Requested_Discount_Pct__c != null
                    && o.Discount_in_Pct__c > r.Requested_Discount_Pct__c) {
                    // wie neu
                } else {
                    continue;
                }
            }
            Discount_Request__c fresh = DiscountApprovalService.buildRequest(
                o, o.Discount_in_Pct__c, o.OwnerId, o.Discount_Reason__c, lic, cfg, repToManager, delegations);
            toInsert.add(fresh);
            current.put(o.Id, fresh);
            oppsWithState.add(o.Id);
            if (fresh.Current_Approver__c != null) {
                if (!notices.containsKey(fresh.Current_Approver__c)) {
                    notices.put(fresh.Current_Approver__c, new List<String>());
                }
                notices.get(fresh.Current_Approver__c).add(DiscountApprovalService.noticeLine(fresh));
            }
        }

        // (c) 445-State-Felder der Chancen pflegen (System-Mode gemessen; Trigger-Kontext)
        List<Opportunity> oppUpdates = new List<Opportunity>();
        for (Opportunity o : opps) {
            if (!oppsWithState.contains(o.Id)) { continue; }
            Discount_Request__c r = current.get(o.Id);
            if (r == null) { continue; }
            if (r.Status__c == 'Pending') {
                oppUpdates.add(new Opportunity(Id = o.Id,
                    Discount_Approval__c = 'Pending',
                    Approval_Requested_On__c = DateTime.now()));
            }
        }

        if (toInsert.isEmpty() && toUpdate.isEmpty() && oppUpdates.isEmpty()) { return current; }

        if (!toUpdate.isEmpty()) { Database.update(toUpdate, true, System.AccessLevel.SYSTEM_MODE); }
        if (!toInsert.isEmpty()) {
            // RB-4 + house-449: Trigger-DML laeuft im FLS-Modus des Users; die Write-PS
            // traegt Entry nur noch read -> Mechanismus-Schreibpfade explizit SYSTEM_MODE.
            Database.insert(toInsert, true, System.AccessLevel.SYSTEM_MODE);
            DiscountApprovalService.requestInsertCount += toInsert.size();
        }
        // Entries erst nach den Request-Inserts (Lookup auf Id)
        for (Discount_Request__c r : toInsert) {
            Discount_Approval_Entry__c e = DiscountApprovalService.buildEntry(r, 'Submitted',
                r.Requested_By__c, 'Manager', null);
            entries.add(e);
        }
        if (!entries.isEmpty()) {
            Database.insert(entries, true, System.AccessLevel.SYSTEM_MODE);
        }
        // RB-3 (Architect PR #239): OWD Private + viewAll runter von Approver-/Write-PS —
        // jeder neue/geaenderte Antrag und jeder neue Eintrag bekommt Read-Shares an die
        // Beteiligten: aktuellen Approver, Stand-in (falls Delegation aktiv), Requester.
        // Dedup ueber (Parent|User)-Set; allOrNone=false, damit ein Duplikat den Chunk
        // nicht kippt. Trigger-Kontext: DML im System-Mode (house-445 gemessen).
        Map<Id, Discount_Request__c> shareTargets = new Map<Id, Discount_Request__c>();
        for (Discount_Request__c r : toInsert) { shareTargets.put(r.Id, r); }
        for (Discount_Request__c r : toUpdate) { shareTargets.put(r.Id, r); }
        Set<String> seenReqShare = new Set<String>();
        for (Discount_Request__c r : shareTargets.values()) {
            List<Id> audience = new List<Id>();
            if (r.Current_Approver__c != null) {
                audience.add(r.Current_Approver__c);
                Discount_Delegation__c del = delegations.get(r.Current_Approver__c);
                if (del != null && del.Stand_In__c != null) { audience.add(del.Stand_In__c); }
            }
            if (r.Requested_By__c != null) { audience.add(r.Requested_By__c); }
            for (Id uid : audience) {
                if (seenReqShare.add(r.Id + '|' + uid)) {
                    reqShares.add(DiscountApprovalService.buildShare(r, uid));
                }
            }
        }
        Set<String> seenEntryShare = new Set<String>();
        for (Discount_Approval_Entry__c e : entries) {
            Discount_Request__c er = shareTargets.get(e.Request__c);
            if (er == null) { continue; }
            List<Id> audience = new List<Id>();
            if (er.Current_Approver__c != null) {
                audience.add(er.Current_Approver__c);
                Discount_Delegation__c del = delegations.get(er.Current_Approver__c);
                if (del != null && del.Stand_In__c != null) { audience.add(del.Stand_In__c); }
            }
            if (er.Requested_By__c != null) { audience.add(er.Requested_By__c); }
            for (Id uid : audience) {
                if (seenEntryShare.add(e.Id + '|' + uid)) {
                    entryShares.add(DiscountApprovalService.buildEntryShare(e, uid));
                }
            }
        }
        if (!reqShares.isEmpty()) { Database.insert(reqShares, false, System.AccessLevel.SYSTEM_MODE); }
        if (!entryShares.isEmpty()) { Database.insert(entryShares, false, System.AccessLevel.SYSTEM_MODE); }
        if (!oppUpdates.isEmpty()) {
            if (deferStateUpdates) {
                pendingStateUpdates.addAll(oppUpdates);   // before-update: Self-Reference vermeiden
            } else {
                Database.update(oppUpdates, true, System.AccessLevel.SYSTEM_MODE);
            }
        }
        if (!notices.isEmpty()) {
            DiscountApprovalService.notifyUsers(notices,
                'Discount approval waiting: these opportunities need your approval before they may be closed as Won:');
        }
        return current;
    }

    private static Boolean deferStateUpdates = false;
    private static List<Opportunity> pendingStateUpdates = new List<Opportunity>();

    /** after-update: die in before-update gesammelten State-Updates flushen (kein Self-Reference). */
    public static void handleAfterUpdate() {
        if (pendingStateUpdates.isEmpty()) { return; }
        List<Opportunity> flush = pendingStateUpdates;
        pendingStateUpdates = new List<Opportunity>();
        Database.update(flush, true, System.AccessLevel.SYSTEM_MODE);
    }

    /** Close-Won-Gate-Meldung oder null wenn durchgelassen (AC1: unter Schwellen; deckender Approved). */
    private static String wonGateMessage(Opportunity o, Discount_Request__c r, Map<Id, Integer> licCounts) {
        if (!DiscountApprovalService.needsApprovalForGate(o)) { return null; }
        Discount_Approval_Config__c cfg = DiscountApprovalService.getConfig();
        if (r == null) {
            return 'Chance cannot be closed as Won: the discount requires an approval and the request '
                + 'could not be attached in this save — save again, then approve the pending request.'
                + DiscountApprovalService.contractGateHint(o);
        }
        if (r.Status__c == 'Pending') {
            return ('Chance cannot be closed as Won: the discount approval is pending at level '
                + r.Current_Level__c + '.');
        }
        if (r.Status__c == 'Rejected') {
            return 'Chance cannot be closed as Won: the discount approval was rejected.';
        }
        if (r.Status__c == 'Invalidated') {
            return 'Chance cannot be closed as Won: the discount approval was invalidated — a new request is required.';
        }
        Integer lic = licCounts.containsKey(o.Id) ? licCounts.get(o.Id) : 0;
        if (!DiscountApprovalService.covers(r, o, cfg, lic)) {
            return 'Chance cannot be closed as Won: the discount approval no longer covers the current deal '
                + '(raised discount, changed amount or added products) — a new request is required.';
        }
        return null;
    }
}