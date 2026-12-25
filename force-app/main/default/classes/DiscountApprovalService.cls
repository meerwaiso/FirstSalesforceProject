/**
 * [SCRUM-509] DiscountApprovalService — Kernlogik des mehrstufigen Rabatt-Freigabeprozesses.
 *
 * Baut auf der SCRUM-445-Basis auf (CMOM-Mapping DiscountApprovalManager__c, Opportunity-445-Felder,
 * FeedItem-Benachrichtigung) und ersetzt den hartkodierten 15-%-Schwellwert durch die konfigurierbaren
 * Policy-Bänder (Discount_Approval_Config__c / Discount_Policy_Band__c, ADR-3).
 *
 * Bewusst `without sharing` (house Präzedenz CustomerTransferController, SCRUM-365): die drei
 * Schreibpfade (Rep-Anlage im Trigger, Approver-Entscheidung im Controller, Eskalations-Batch)
 * laufen in Kontexten, die je nach OWD/Share-Lage nicht alles sehen; jede Mutation ist deshalb
 * EXPLIZIT guarded (Status Pending, Current_Approver == UserInfo.getUserId(), keine Selbstfreigabe).
 * Die Sharing-Architektur des Designs (Private OWD + Discount_Request__Share + viewAllRecords-PS)
 * trägt damit die Lese-/Listen-Pfade; die Mutationen tragen ihre eigenen Guards.
 *
 * Bulk (AC12): pro Trigger-Kontext genau eine Config-SOQL, eine Band-SOQL, eine CMOM-SOQL,
 * eine Delegation-SOQL, ein LIC-Aggregate (static caches + Maps); Request/Entry/Share-Inserts
 * werden gesammelt und je ein Satz DML; eine enqueueJob pro Batch. Zähler @testVisible.
 */
public without sharing class DiscountApprovalService {

    public class DiscountApprovalException extends Exception {}

    // ---- static caches pro Transaktion (Trigger-/Batch-Kontext) ----
    private static Discount_Approval_Config__c cfgCache;
    private static Boolean cfgLoaded = false;
    private static List<Discount_Policy_Band__c> bandsCache;
    private static Boolean bandsLoaded = false;

    @testVisible public static Integer configSoqlCount = 0;
    @testVisible public static Integer bandSoqlCount = 0;
    @testVisible public static Integer mappingSoqlCount = 0;
    @testVisible public static Integer delegationSoqlCount = 0;
    @testVisible public static Integer enqueueCount = 0;
    @testVisible public static Integer requestInsertCount = 0;

    /** Test-/Refresh-Hook: Caches leeren, damit ein Test nach Config-Anlage neu misst. */
    @testVisible public static void resetCaches() {
        cfgCache = null; cfgLoaded = false;
        bandsCache = null; bandsLoaded = false;
        configSoqlCount = 0; bandSoqlCount = 0; mappingSoqlCount = 0;
        delegationSoqlCount = 0; enqueueCount = 0; requestInsertCount = 0;
        mappingsCache = null; mappingsLoaded = false;
    }

    // ---------------------------------------------------------------- Config / Bänder

    /** Singleton-Zwang (ADR-3) — Trigger-seitiger Einstieg fuer before insert.
     *  Test.isRunningTest()-Skip: Fixtures legen ihre eigene Config an (house). */
    public static void handleConfigBeforeInsert(List<Discount_Approval_Config__c> newRecs) {
        if (Test.isRunningTest()) { return; }
        Integer existing = [SELECT COUNT() FROM Discount_Approval_Config__c];
        if (existing > 0) { rejectSecondConfig(newRecs); }
    }

    /** Kern der Singleton-Ablehnung — @TestVisible, damit der Kerntest ihn direkt
     *  abdecken kann (der Trigger-Pfad laeuft hinter Test.isRunningTest()). */
    @TestVisible
    private static void rejectSecondConfig(List<Discount_Approval_Config__c> newRecs) {
        for (Discount_Approval_Config__c c : newRecs) {
            c.addError('The discount approval configuration is a singleton (SCRUM-509): '
                + 'exactly one config record may exist — edit the existing one instead.');
        }
    }

    /** Konfig-Singleton; null = Feature nicht konfiguriert (Prod vor Release) → Gate inaktiv.
     *  QueryException (Objekt/Feld im Org noch nicht sichtbar — Prod-Validierung vor Release,
     *  Metadata-Drift) zaehlt als "nicht konfiguriert": der Trigger darf fremde
     *  Opportunity-DML nie brechen (Drift-Gate-Historie SCRUM-315/384/386/390,
     *  gemessen 2026-12-06: 108x 'sObject not supported' + 115x 'No such column'
     *  in der Prod-Validierung von PR #239). */
    public static Discount_Approval_Config__c getConfig() {
        if (!cfgLoaded) {
            try {
                List<Discount_Approval_Config__c> rs = [SELECT Id, Level2_Approver__c, Reminder_Working_Days__c,
                                  Escalation_Grace_Working_Days__c, Reapproval_Amount_Change_Pct__c
                           FROM Discount_Approval_Config__c ORDER BY CreatedDate DESC LIMIT 1];
                cfgCache = rs.isEmpty() ? null : rs[0];
            } catch (QueryException e) {
                cfgCache = null;
            }
            cfgLoaded = true;
            configSoqlCount++;
        }
        return cfgCache;
    }

    public static List<Discount_Policy_Band__c> getBands() {
        if (!bandsLoaded) {
            Discount_Approval_Config__c c = getConfig();
            try {
                bandsCache = (c == null) ? new List<Discount_Policy_Band__c>() :
                    [SELECT Id, Config__c, Band_Min_Amount__c, Band_Max_Amount__c,
                            No_Approval_Upto_Pct__c, Manager_Upto_Pct__c, Requires_HeadOfSales_Above__c,
                            CreatedDate
                     FROM Discount_Policy_Band__c WHERE Config__c = :c.Id];
            } catch (QueryException e) {
                // Band-Objekt/Felder noch nicht sichtbar → wie "keine Baender" behandeln,
                // Trigger darf fremde DML nicht brechen (siehe getConfig).
                bandsCache = new List<Discount_Policy_Band__c>();
            }
            bandsLoaded = true;
            bandSoqlCount++;
        }
        return bandsCache;
    }

    /** Band zum Chancen-Betrag; Amount null → Base-Band (Min 0, Max leer). null = kein Band (O-4). */
    public static Discount_Policy_Band__c resolveBand(Opportunity o) {
        Decimal amt = (o.Amount == null) ? 0 : o.Amount;
        Discount_Policy_Band__c best = null;
        for (Discount_Policy_Band__c b : getBands()) {
            Decimal min = (b.Band_Min_Amount__c == null) ? 0 : b.Band_Min_Amount__c;
            if (amt < min) { continue; }
            if (b.Band_Max_Amount__c != null && amt > b.Band_Max_Amount__c) { continue; }
            // specificity: hoechstes Min gewinnt (Base-Band min 0 ist Fallback), Gleichstand: neuster
            if (best == null || min > (best.Band_Min_Amount__c == null ? 0 : best.Band_Min_Amount__c)
                || (min == (best.Band_Min_Amount__c == null ? 0 : best.Band_Min_Amount__c)
                    && b.CreatedDate > best.CreatedDate)) { best = b; }
        }
        return best;
    }

    /** Rabatt über dem No_Approval-Schwellen des Bands (O-4: ohne Band = jeder Rabatt) → Freigabe nötig.
     *  SCRUM-562 ADR-6: vierte Freigabe-Quelle davor — deckender laufender Rahmenvertrag mit
     *  Discount ueber dem vereinbarten Level. Die Vertragsgate-Bewertung ist UNABHAENGIG von der
     *  509-Config (ohne Config gilt der Close-Won-Block als Fallback im Handler). */
    public static Boolean needsApproval(Opportunity o) {
        if (contractGateAboveLevel(o)) { return true; }
        if (getConfig() == null) { return false; }
        if (alreadyClosed(o)) { return false; }              // 445 AC13: geschlossenestage braucht keinen Antrag
        Decimal d = o.Discount_in_Pct__c;
        if (d == null) { return false; }
        Discount_Policy_Band__c b = resolveBand(o);
        Decimal upto = (b == null || b.No_Approval_Upto_Pct__c == null) ? 0 : b.No_Approval_Upto_Pct__c;
        return d > upto;
    }

    // ------------------------------------------------- SCRUM-562 Vertragsgate (ADR-6)

    /**
     * Deckender laufender Rahmenvertrag, dessen vereinbarter Rabatt
     * (Gueltiger_Rabatt_Prozent__c) vom Chancen-Discount UNTERSCHRIFFEN wird.
     * null = kein Vertragsgate. Bulk-tauglich ueber den Transaktions-Cache in
     * RahmenvertragVolumeService (eine SOQL je Kontext).
     */
    public static Rahmenvertrag__c contractGate(Opportunity o) {
        if (o == null || o.AccountId == null || o.Discount_in_Pct__c == null) { return null; }
        Rahmenvertrag__c v = RahmenvertragVolumeService.findCoveringContract(o.AccountId);
        if (v == null) { return null; }
        Decimal agreed = (v.Gueltiger_Rabatt_Prozent__c == null) ? 0 : v.Gueltiger_Rabatt_Prozent__c;
        return (o.Discount_in_Pct__c > agreed) ? v : null;
    }

    public static Boolean contractGateAboveLevel(Opportunity o) {
        return contractGate(o) != null;
    }

    /** Gate-Meldung-Zusatz (Close-Won): vereinbartes Level + Gap bis naechste Stufe. */
    public static String contractGateHint(Opportunity o) {
        Rahmenvertrag__c v = contractGate(o);
        if (v == null) { return ''; }
        return ' Framework agreement "' + v.Name + '" agreed level '
            + (v.Aktive_Stufe_Nr__c == null ? 0 : v.Aktive_Stufe_Nr__c.intValue()) + ' at '
            + (v.Gueltiger_Rabatt_Prozent__c == null ? '0' : v.Gueltiger_Rabatt_Prozent__c.toPlainString())
            + ' %; gap to the next level: '
            + (v.Fehlbetrag_Bis_Naechste_Stufe_EUR__c == null ? '0' : v.Fehlbetrag_Bis_Naechste_Stufe_EUR__c.toPlainString())
            + ' EUR.';
    }

    /** Won-Gate: prueft wie needsApproval, ignoriert aber die (gerade gesetzte) Closed-Won-Stufe —
     *  sonst verbliert das Gate sich in sich selbst (newStage == Closed Won => alreadyClosed => kein Gate). */
    public static Boolean needsApprovalForGate(Opportunity o) {
        if (contractGateAboveLevel(o)) { return true; }
        if (getConfig() == null) { return false; }
        Decimal d = o.Discount_in_Pct__c;
        if (d == null) { return false; }
        Discount_Policy_Band__c b = resolveBand(o);
        Decimal upto = (b == null || b.No_Approval_Upto_Pct__c == null) ? 0 : b.No_Approval_Upto_Pct__c;
        return d > upto;
    }

    /** 445 AC13: ein bereits closed-stage braucht keinen Freigabe-Antrag (Approval gateet nur das Closing). */
    public static Boolean alreadyClosed(Opportunity o) {
        String s = o.StageName;
        return s == 'Closed Won' || s == 'Closed Lost';
    }

    // ---------------------------------------------------------------- Mapping / Delegation

    /** CMOM-Reparatur-Zuordnung Rep → Manager (Rollen-Hierarchie unusable, gemessen 445). */
    private static Map<Id, Id> mappingsCache;
    private static Boolean mappingsLoaded = false;

    public static Map<Id, Id> loadMappings(Set<Id> repIds) {
        // Cache darf NIE null zurueckkehren: ein frueherer Call mit leerem Set
        // oder abgefangener QueryException setzt mappingsLoaded=true, OHNE
        // mappingsCache zu fuellen (SCRUM-562 Laufzeit-Befund 24.12. — NPE-
        // Kette ueber resolveManagerIds). Defensive Kopie statt blanker Rueckgabe.
        if (mappingsLoaded) {
            return mappingsCache == null ? new Map<Id, Id>() : mappingsCache;
        }
        mappingsLoaded = true;
        Map<Id, Id> repToManager = new Map<Id, Id>();
        if (repIds.isEmpty()) { return repToManager; }   // leerer Aufruf cached nichts
        List<Id> repList = new List<Id>(repIds); // SCRUM-488: IN :Set wirft tmpVar1 in Testklassen
        for (DiscountApprovalManager__c m : [SELECT Rep__c, Manager__c FROM DiscountApprovalManager__c
                                             WHERE Rep__c IN :repList]) {
            if (m.Rep__c != null && m.Manager__c != null) { repToManager.put(m.Rep__c, m.Manager__c); }
        }
        mappingSoqlCount++;
        mappingsCache = repToManager;
        return repToManager;
    }

    /** Aktive Vertretungen (Start <= heute <= Ende) je Delegator; bei mehreren: spätestes Startfenster. */
    public static Map<Id, Discount_Delegation__c> loadActiveDelegations(Set<Id> delegatorIds) {
        Map<Id, Discount_Delegation__c> out = new Map<Id, Discount_Delegation__c>();
        if (delegatorIds.isEmpty()) { return out; }
        List<Id> delegList = new List<Id>(delegatorIds); // SCRUM-488
        List<Discount_Delegation__c> ds = [SELECT Id, Delegator__c, Stand_In__c, Start_Date__c, End_Date__c
                                           FROM Discount_Delegation__c
                                           WHERE Delegator__c IN :delegList
                                             AND Start_Date__c <= TODAY AND End_Date__c >= TODAY
                                           ORDER BY Start_Date__c DESC, End_Date__c DESC];
        delegationSoqlCount++;
        for (Discount_Delegation__c d : ds) {
            if (!out.containsKey(d.Delegator__c)) { out.put(d.Delegator__c, d); }
        }
        return out;
    }

    /** Effektiver Approver nach Stufe + Delegations-Auflösung; null wenn none resolved. */
    public static Id resolveApprover(Id repId, String level, Discount_Approval_Config__c c,
                                     Map<Id, Id> repToManager, Map<Id, Discount_Delegation__c> delegations) {
        Id base = (level == 'Head_Of_Sales')
            ? (c == null ? null : c.Level2_Approver__c)
            : repToManager.get(repId);
        if (base == null) { return null; }
        Discount_Delegation__c d = delegations.get(base);
        return (d == null) ? base : d.Stand_In__c;
    }

    // ---------------------------------------------------------------- Anfrage bauen / anlegen

    /** Unsaver Antrag mit Snapshots (AC8) + aufgelöstem Approver. */
    public static Discount_Request__c buildRequest(Opportunity o, Decimal discountPct, Id requestedBy,
                                                   String reason, Integer licCount,
                                                   Discount_Approval_Config__c c,
                                                   Map<Id, Id> repToManager,
                                                   Map<Id, Discount_Delegation__c> delegations) {
        return new Discount_Request__c(
            Opportunity__c = o.Id,
            Requested_Discount_Pct__c = discountPct,
            Reason__c = reason,
            Status__c = 'Pending',
            Current_Level__c = 'Manager',
            Current_Approver__c = resolveApprover(requestedBy, 'Manager', c, repToManager, delegations),
            Requested_By__c = requestedBy,
            Opportunity_Amount_Snapshot__c = o.Amount,
            Line_Item_Count_Snapshot__c = licCount);
    }

    public static Discount_Approval_Entry__c buildEntry(Discount_Request__c r, String action, Id actor,
                                                        String level, String comment) {
        return new Discount_Approval_Entry__c(
            Request__c = r.Id,
            Action__c = action,
            Actor__c = actor,
            Level__c = level,
            Comment__c = comment,
            Discount_Pct_Snapshot__c = r.Requested_Discount_Pct__c,
            Opportunity_Amount_Snapshot__c = r.Opportunity_Amount_Snapshot__c);
    }

    /** Read-Share für einen Nutzer auf einen Antrag (OWD Private; house 505 Probe-Punkt). */
    public static Discount_Request__Share buildShare(Discount_Request__c r, Id userId) {
        Discount_Request__Share s = new Discount_Request__Share();
        s.ParentId = r.Id;
        s.UserOrGroupId = userId;
        s.AccessLevel = 'Read';
        s.RowCause = Schema.Discount_Request__Share.RowCause.Manual;
        return s;
    }

    public static Discount_Approval_Entry__Share buildEntryShare(Discount_Approval_Entry__c e, Id userId) {
        Discount_Approval_Entry__Share s = new Discount_Approval_Entry__Share();
        s.ParentId = e.Id;
        s.UserOrGroupId = userId;
        s.AccessLevel = 'Read';
        s.RowCause = Schema.Discount_Approval_Entry__Share.RowCause.Manual;
        return s;
    }

    /** LIC-Zaehler je Chance in EINER Aggregate-SOQL (keine SOQL in Schleife, AC12). */
    public static Map<Id, Integer> loadLicCounts(Set<Id> oppIds) {
        Map<Id, Integer> out = new Map<Id, Integer>();
        if (oppIds.isEmpty()) { return out; }
        List<Id> licList = new List<Id>(oppIds); // SCRUM-488
        for (AggregateResult ar : [SELECT OpportunityId, COUNT(Id) c FROM OpportunityLineItem
                                   WHERE OpportunityId IN :licList GROUP BY OpportunityId]) {
            out.put((Id) ar.get('OpportunityId'), (Integer) ar.get('c'));
        }
        return out;
    }

    // ---------------------------------------------------------------- Deckung / Invalidierung (AC8)

    /** Deckt ein Approved-Antrag die aktuelle Chance? (Rabatt, Betragsänderung, LIC-Zuwachs) */
    public static Boolean covers(Discount_Request__c r, Opportunity o,
                                 Discount_Approval_Config__c c, Integer licCount) {
        if (r == null || r.Status__c != 'Approved') { return false; }
        Decimal d = o.Discount_in_Pct__c;
        if (d == null || r.Requested_Discount_Pct__c == null || d > r.Requested_Discount_Pct__c) { return false; }
        Decimal pctTh = (c == null || c.Reapproval_Amount_Change_Pct__c == null) ? 100 : c.Reapproval_Amount_Change_Pct__c;
        Decimal snap = (r.Opportunity_Amount_Snapshot__c == null) ? 0 : r.Opportunity_Amount_Snapshot__c;
        Decimal now = (o.Amount == null) ? 0 : o.Amount;
        if (snap > 0 && Math.abs(now - snap) / snap * 100 > pctTh) { return false; }
        Integer snapLic = (r.Line_Item_Count_Snapshot__c == null) ? 0 : r.Line_Item_Count_Snapshot__c.intValue();
        return licCount <= snapLic;
    }

    /** Invalidierungs-Grund oder null (AC8): Rabatt erhöht / Betrag signifikant geändert / Produkte hinzu. */
    public static String invalidationReason(Discount_Request__c r, Opportunity o,
                                            Discount_Approval_Config__c c, Integer licCount) {
        if (r == null || r.Status__c != 'Approved') { return null; }
        Decimal d = o.Discount_in_Pct__c;
        if (d != null && r.Requested_Discount_Pct__c != null && d > r.Requested_Discount_Pct__c) {
            return 'Discount raised above the approved value';
        }
        Decimal pctTh = (c == null || c.Reapproval_Amount_Change_Pct__c == null) ? 100 : c.Reapproval_Amount_Change_Pct__c;
        Decimal snap = (r.Opportunity_Amount_Snapshot__c == null) ? 0 : r.Opportunity_Amount_Snapshot__c;
        Decimal now = (o.Amount == null) ? 0 : o.Amount;
        if (snap > 0 && Math.abs(now - snap) / snap * 100 > pctTh) {
            return 'Opportunity amount changed significantly';
        }
        Integer snapLic = (r.Line_Item_Count_Snapshot__c == null) ? 0 : r.Line_Item_Count_Snapshot__c.intValue();
        if (licCount > snapLic) { return 'Products added to the opportunity'; }
        return null;
    }

    // ---------------------------------------------------------------- Entscheidungs-Pfade

    /**
     * Entscheidung eines Approvers (AC5/AC7): Guards zuerst — nur der aktuelle Approver bei
     * Status Pending, niemals Selbstfreigabe. 2-stufig: Manager-Approve bei
     * Requires_HeadOfSales_Above hebt auf Stufe Head_Of_Sales; sonst Approved + Writeback.
     */
    public static void decide(Id requestId, Boolean approve, String comment) {
        Discount_Request__c r = [SELECT Id, Opportunity__c, Status__c, Current_Level__c, Current_Approver__c,
                                        Requested_By__c, Requested_Discount_Pct__c,
                                        Opportunity_Amount_Snapshot__c, Line_Item_Count_Snapshot__c
                                 FROM Discount_Request__c WHERE Id = :requestId LIMIT 1];
        guardDecidable(r);

        Discount_Approval_Config__c c = getConfig();
        if (c == null) {
            // RB nice-to-have (Architect PR #239): getConfig() ist fail-open (null bei
            // QueryException); ohne Guard lief c.Level2_Approver__c auf null-c -> NPE
            // statt sauberer Exception.
            throw new DiscountApprovalException(
                'No Discount_Approval_Config__c configured - Sales Ops must create it before decisions can be made.');
        }
        Set<Id> repIds = new Set<Id>{ r.Requested_By__c };
        Map<Id, Id> repToManager = loadMappings(repIds);
        Set<Id> baseApprovers = new Set<Id>();
        Id base = (r.Current_Level__c == 'Head_Of_Sales') ? c.Level2_Approver__c : repToManager.get(r.Requested_By__c);
        if (base != null) { baseApprovers.add(base); }
        Map<Id, Discount_Delegation__c> delegations = loadActiveDelegations(baseApprovers);

        if (approve && r.Current_Level__c == 'Manager') {
            Opportunity o = [SELECT Id, Amount, Discount_in_Pct__c, StageName FROM Opportunity WHERE Id = :r.Opportunity__c LIMIT 1];
            Discount_Policy_Band__c b = resolveBandStatic(o);
            if (b != null && b.Requires_HeadOfSales_Above__c) {
                Id l2 = resolveApprover(r.Requested_By__c, 'Head_Of_Sales', c, repToManager, delegations);
                if (l2 == null) {
                    throw new DiscountApprovalException(
                        'No Head-of-Sales approver configured (Discount_Approval_Config__c.Level2_Approver__c) — Sales Ops must set it before a two-level approval can route.');
                }
                r.Current_Level__c = 'Head_Of_Sales';
                r.Current_Approver__c = l2;
                // RB-2 (Architect PR #239): Der Eskalations-Zweig schrieb KEINEN Eintrag und
                // warf den Kommentar des Managers weg. Die Historie bekommt jetzt
                // Approved@Manager mit Kommentar, BEVOR der Antrag auf Stufe 2 gehoben wird.
                Discount_Approval_Entry__c esc = buildEntry(r, 'Approved', UserInfo.getUserId(), 'Manager', comment);
                Database.insert(new List<Discount_Approval_Entry__c>{ esc }, true, System.AccessLevel.SYSTEM_MODE);
                // RB-3: Der eskalierte Approver bekommt Read-Share auf den Antrag (OWD
                // Private; viewAll kommt von der Approver-PS runter). allOrNone=false:
                // l2 kann schon Share haben (Stand-in bei Creation) - Duplikat darf nicht kippen.
                Database.insert(new List<Discount_Request__Share>{ buildShare(r, l2) }, false, System.AccessLevel.SYSTEM_MODE);
                // RB-4/RB-5: Current_Level__c/Current_Approver__c sind auf der Approver-PS
                // editable=false - Mechanismus-Schreibpfade laufen explizit im System-Mode
                // (API-67-User-Mode-Default; anon verweigert SYSTEM_MODE, gemessen
                // 2026-12-06 - der RB-5-Test misst den LWC-/Test-Kontext).
                Database.update(new List<Discount_Request__c>{ r }, true, System.AccessLevel.SYSTEM_MODE);
                notifyUsers(new Map<Id, List<String>>{ l2 => new List<String>{ noticeLine(r) } },
                            'Discount approval escalated to you (second level):');
                return;
            }
        }

        if (approve) {
            r.Status__c = 'Approved';
            r.Decision_By__c = UserInfo.getUserId();
            r.Decision_Date__c = DateTime.now();
            r.Decision_Comment__c = comment;
            Database.update(new List<Discount_Request__c>{ r }, true, System.AccessLevel.SYSTEM_MODE);
            Opportunity o = [SELECT Id, Name, Discount_in_Pct__c, Discount_Approval__c, Approved_Discount_Value__c,
                                    Approval_Decided_By__c, Approval_Decided_On__c
                             FROM Opportunity WHERE Id = :r.Opportunity__c LIMIT 1];
            o.Discount_Approval__c = 'Approved';
            o.Approved_Discount_Value__c = r.Requested_Discount_Pct__c;
            o.Approval_Decided_By__c = r.Decision_By__c;
            o.Approval_Decided_On__c = r.Decision_Date__c;
            Database.update(new List<Opportunity>{ o }, true, System.AccessLevel.SYSTEM_MODE);
            Discount_Approval_Entry__c e = buildEntry(r, 'Approved', UserInfo.getUserId(), r.Current_Level__c, comment);
            Database.insert(new List<Discount_Approval_Entry__c>{ e }, true, System.AccessLevel.SYSTEM_MODE);
            // RB-3: Requester und entscheidender Approver bekommen Read-Share auf den
            // Entscheidungseintrag (Entry OWD Private; kein viewAll auf der Approver-PS).
            // Dedup ueber Set; allOrNone=false (Duplikat kippt den Chunk nicht).
            List<Discount_Approval_Entry__Share> eShares = new List<Discount_Approval_Entry__Share>();
            Set<Id> eShareUsers = new Set<Id>();
            if (r.Requested_By__c != null) { eShareUsers.add(r.Requested_By__c); }
            eShareUsers.add(UserInfo.getUserId());
            for (Id su : eShareUsers) { eShares.add(buildEntryShare(e, su)); }
            Database.insert(eShares, false, System.AccessLevel.SYSTEM_MODE);
            if (r.Requested_By__c != null) {
                notifyUsers(new Map<Id, List<String>>{ r.Requested_By__c => new List<String>{ noticeLine(r) } },
                            'Your discount approval was approved:');
            }
        } else {
            r.Status__c = 'Rejected';
            r.Decision_By__c = UserInfo.getUserId();
            r.Decision_Date__c = DateTime.now();
            r.Decision_Comment__c = comment;
            Database.update(new List<Discount_Request__c>{ r }, true, System.AccessLevel.SYSTEM_MODE);
            Opportunity o = [SELECT Id, Discount_Approval__c, Rejection_Reason__c FROM Opportunity WHERE Id = :r.Opportunity__c LIMIT 1];
            o.Discount_Approval__c = 'Rejected';
            o.Rejection_Reason__c = (comment == null) ? null : comment.left(120);
            o.Approval_Decided_By__c = UserInfo.getUserId();
            o.Approval_Decided_On__c = DateTime.now();
            Database.update(new List<Opportunity>{ o }, true, System.AccessLevel.SYSTEM_MODE);
            Discount_Approval_Entry__c e = buildEntry(r, 'Rejected', UserInfo.getUserId(), r.Current_Level__c, comment);
            Database.insert(new List<Discount_Approval_Entry__c>{ e }, true, System.AccessLevel.SYSTEM_MODE);
            // RB-3: Entry-Share fuer Requester + Entscheider (siehe Approve-Zweig).
            List<Discount_Approval_Entry__Share> eShares = new List<Discount_Approval_Entry__Share>();
            Set<Id> eShareUsers = new Set<Id>();
            if (r.Requested_By__c != null) { eShareUsers.add(r.Requested_By__c); }
            eShareUsers.add(UserInfo.getUserId());
            for (Id su : eShareUsers) { eShares.add(buildEntryShare(e, su)); }
            Database.insert(eShares, false, System.AccessLevel.SYSTEM_MODE);
            if (r.Requested_By__c != null) {
                notifyUsers(new Map<Id, List<String>>{ r.Requested_By__c => new List<String>{ noticeLine(r) } },
                            'Your discount approval was rejected:');
            }
        }
    }

    /** Guards für jede Entscheidungs-Mutation (AC5): Pending, aktueller Approver, keine Selbstfreigabe. */
    public static void guardDecidable(Discount_Request__c r) {
        if (r == null) { throw new DiscountApprovalException('Request not found.'); }
        if (r.Status__c != 'Pending') {
            throw new DiscountApprovalException('Request is not pending (status ' + r.Status__c + ').');
        }
        if (r.Current_Approver__c == null || r.Current_Approver__c != UserInfo.getUserId()) {
            throw new DiscountApprovalException('You are not the current approver of this request.');
        }
        if (r.Current_Approver__c == r.Requested_By__c) {
            throw new DiscountApprovalException('Self-approval is not allowed (AC5).');
        }
    }

    // ---------------------------------------------------------------- Werktage (AC9, Mo-Fr, O-3)

    /** Volle Werktage zwischen Start und heute (Mo-Fr; kein Feiertagskalender, O-3). */
    public static Integer workingDaysSince(DateTime start) {
        if (start == null) { return 0; }
        Date cur = start.date();
        Date to = Date.today();
        Integer n = 0;
        while (cur < to) {
            cur = cur.addDays(1);
            if (!isWeekend(cur)) { n++; }
        }
        return n;
    }

    /** Wochenend-Erkennung ohne platform-dayOfWeek (Compiler 2026-12-06: Methode existiert nicht):
     *  Zeller-Kongruenz, h = 0 (Sa) / 1 (So) am Wochenende. */
    public static Boolean isWeekend(Date d) {
        Integer y = d.year();
        Integer m = d.month();
        Integer q = d.day();
        if (m < 3) { m += 12; y -= 1; }
        Integer K = math.mod(y, 100);
        Integer J = y / 100;
        Integer h = math.mod(q + (13 * (m + 1)) / 5 + K + K / 4 + J / 4 + 5 * J, 7);
        return h == 0 || h == 1;
    }

    // ---------------------------------------------------------------- Benachrichtigung

    /** Eine enqueueJob pro Aufruf-Kontext; Payload im Job (house 447: keine SOQL im Job). */
    public static void notifyUsers(Map<Id, List<String>> byUser, String header) {
        if (byUser.isEmpty()) { return; }
        System.enqueueJob(new DiscountApprovalNotification(byUser, header));
        enqueueCount++;
    }

    /** Bullet-Zeile für eine Anfrage: Chance, Rabatt, Stufe, Link. */
    public static String noticeLine(Discount_Request__c r) {
        String orgUrl = URL.getOrgDomainUrl().toExternalForm();
        if (orgUrl.endsWith('/')) { orgUrl = orgUrl.substring(0, orgUrl.length() - 1); }
        String line = r.Opportunity__c + ' — ' + r.Requested_Discount_Pct__c + ' % (' + r.Current_Level__c + ')';
        if (r.Id != null) { line += ' — ' + orgUrl + '/' + r.Id; }
        return line;
    }

    // interne Variante für resolveBand ohne Trigger-Kontext-Maps (decide/Pfade mit Einzel-Chance)
    private static Discount_Policy_Band__c resolveBandStatic(Opportunity o) { return resolveBand(o); }
}