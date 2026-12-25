/**
 * [SCRUM-562] RahmenvertragVolumeService — Kernlogik des Volumen-Recalcs.
 *
 * Design: docs/SCRUM-562-design.md ADR-3/ADR-4/ADR-11. Deckende Verträge =
 * Teilbaum von Vertrag.Kunde__c MINUS Teilbäume ausgeschlossener Konten
 * (Rahmenvertrag_Ausnahme__c). Summe = gewonnenen Chancen (IsWon) der
 * gedeckten Konten mit CloseDate im Vertragszeitraum. Level = höchste
 * Stufe (max Stufe_Nr) mit Schwelle <= Erreichtes; Gap = niedrigste
 * nicht erreichte Schwelle. Abgelaufene Verträge (Ende < Today) werden
 * ÜBERSPRUNGEN → Summen frieren ein (ADR-9).
 *
 * Bulk (Design §Governor-Limits): ein Account-Baum-SOQL, eine Stufen-SOQL,
 * eine Ausnahme-SOQL, pro betroffenem Vertrag EIN Aggregate-SOQL; keine
 * SOQL in Schleifen über Konten. Queries + DML laufen in SYSTEM_MODE
 * (Haus 521 ADR-3: der async Pfad darf nicht von den FLS-Rechten des
 * Enqueuers abhängen). QueryException wird wie "keine Daten" behandelt —
 * der Recalc darf fremde DML nie brechen (Haus-Präzedenz 509 getConfig).
 *
 * 509-Integration (ADR-6): findCoveringContract liefert den deckenden
 * laufenden Vertrag je Konto (Cache pro Transaktion) — aus ihm bewertet
 * DiscountApprovalService die vierte Freigabe-Quelle.
 */
public without sharing class RahmenvertragVolumeService {

    /** ADR-11 v2 (Nutzer bestaetigt 24.12.): "deutlich hinterher" = UNTER 40 %
     *  der Zusage — konfigurierbar ueber SCRUM562_WarnConfig__mdt (Record
     *  "Standard", Haus 428), Fallback die DEFAULT-Konstante. 45 % warnt nicht,
     *  40 % genau warnt nicht (strikt <). */
    public static final Decimal DEFAULT_AT_RISK_FRACTION = 0.4;
    /** ADR-10: Erinnerung startet so viele Tage vor Ende — gleiche Config, Fallback 90. */
    public static final Integer DEFAULT_RENEWAL_REMINDER_DAYS = 90;

    // ---- Config-Lesestelle (Spec v2 / ADR-11 v2) ----
    // Eine Stelle fuer beide Consumer (RiskBatch-Filter+Meldungstext und
    // computeRisk), damit Flag und Warnung nie divergieren. Wert 40 (Prozent)
    // wird hier einmal in eine Fraction (/100) uebersetzt.
    @TestVisible private static Decimal testAtRiskFraction;
    @TestVisible private static Integer testRenewalReminderDays;
    private static Decimal atRiskFractionCache;
    private static Integer renewalReminderDaysCache;

    public static Decimal atRiskFraction() {
        if (testAtRiskFraction != null) { return testAtRiskFraction; }
        if (atRiskFractionCache == null) {
            atRiskFractionCache = DEFAULT_AT_RISK_FRACTION;
            for (SCRUM562_WarnConfig__mdt c : [SELECT Gefaehrdung_Schwelle_Prozent__c
                                              FROM SCRUM562_WarnConfig__mdt
                                              WHERE DeveloperName = 'Standard' LIMIT 1]) {
                if (c.Gefaehrdung_Schwelle_Prozent__c != null) {
                    atRiskFractionCache = c.Gefaehrdung_Schwelle_Prozent__c / 100;
                }
            }
        }
        return atRiskFractionCache;
    }

    public static Integer renewalReminderDays() {
        if (testRenewalReminderDays != null) { return testRenewalReminderDays; }
        if (renewalReminderDaysCache == null) {
            renewalReminderDaysCache = DEFAULT_RENEWAL_REMINDER_DAYS;
            for (SCRUM562_WarnConfig__mdt c : [SELECT Erneuerungserinnerung_Tage__c
                                              FROM SCRUM562_WarnConfig__mdt
                                              WHERE DeveloperName = 'Standard' LIMIT 1]) {
                if (c.Erneuerungserinnerung_Tage__c != null) {
                    renewalReminderDaysCache = Integer.valueOf(c.Erneuerungserinnerung_Tage__c);
                }
            }
        }
        return renewalReminderDaysCache;
    }
    /** Chunk für Recalc-Jobs (Haus 521 GroupRollupJob). */
    public static final Integer JOB_CHUNK = 2000;

    // ---- Transaktions-Caches ----
    private static Map<Id, Id> parentCache;
    private static Map<Id, List<Id>> childrenCache;
    private static Map<Id, List<Rahmenvertrag__c>> contractsByAccountCache;
    private static Boolean contractsByAccountLoaded = false;
    /** Dedup: pro Transaktion bereits recalculte Verträge nicht doppelt schreiben. */
    private static Set<Id> recalculatedThisTx = new Set<Id>();

    @TestVisible public static Integer accountSoqlCount = 0;
    @TestVisible public static Integer contractSoqlCount = 0;
    @TestVisible public static Integer aggregateSoqlCount = 0;
    @TestVisible public static Integer updateCount = 0;

    /** Test-/Refresh-Hook: Caches leeren, damit ein Test nach Datenanlage neu misst. */
    @TestVisible public static void resetCaches() {
        parentCache = null;
        childrenCache = null;
        contractsByAccountCache = null;
        contractsByAccountLoaded = false;
        recalculatedThisTx.clear();
        atRiskFractionCache = null;
        renewalReminderDaysCache = null;
        testAtRiskFraction = null;
        testRenewalReminderDays = null;
        accountSoqlCount = 0;
        contractSoqlCount = 0;
        aggregateSoqlCount = 0;
        updateCount = 0;
    }

    // ---------------------------------------------------------------- Baum

    /** Gesamter Account-Baum (Id → ParentId), eine SOQL, SYSTEM_MODE. */
    private static Map<Id, Id> parentMap() {
        if (parentCache == null) {
            parentCache = new Map<Id, Id>();
            try {
                for (Account a : [SELECT Id, ParentId FROM Account WITH SYSTEM_MODE]) {
                    parentCache.put(a.Id, a.ParentId);
                }
            } catch (QueryException e) {
                parentCache = new Map<Id, Id>();
            }
            accountSoqlCount++;
        }
        return parentCache;
    }

    private static Map<Id, List<Id>> childrenMap() {
        if (childrenCache == null) {
            childrenCache = new Map<Id, List<Id>>();
            for (Id id : parentMap().keySet()) {
                Id p = parentMap().get(id);
                if (p != null) {
                    if (!childrenCache.containsKey(p)) {
                        childrenCache.put(p, new List<Id>());
                    }
                    childrenCache.get(p).add(id);
                }
            }
        }
        return childrenCache;
    }

    /** Teilbaum (inkl. Root) über das Kind-Map — In-Memory, keine SOQL. */
    public static Set<Id> subtree(Id rootId) {
        Set<Id> result = new Set<Id>{ rootId };
        List<Id> queue = new List<Id>{ rootId };
        Map<Id, List<Id>> children = childrenMap();
        while (!queue.isEmpty()) {
            Id current = queue.remove(0);
            List<Id> kids = children.get(current);
            if (kids == null) { continue; }
            for (Id kid : kids) {
                if (result.add(kid)) {
                    queue.add(kid);
                }
            }
        }
        return result;
    }

    /** Ancestor-Kette (inkl. self) eines Kontos — In-Memory über das Parent-Map. */
    public static Set<Id> ancestorChain(Id accountId) {
        Set<Id> chain = new Set<Id>();
        Map<Id, Id> parents = parentMap();
        Id current = accountId;
        Integer guard = 0;
        while (current != null && guard < 100) {
            if (!chain.add(current)) { break; } // Zyklus-Schutz (Haus GroupRollupCycleGuard-Gedanke)
            current = parents.get(current);
            guard++;
        }
        return chain;
    }

    // ---------------------------------------------------------------- Deckung (509-Gate)

    /**
     * Deckende, laufende Verträge je Konto — eine SOQL über die Ancestor-
     * Ketten aller angefragten Konten, Cache pro Transaktion. Bei mehreren
     * Treffern in einer Kette gewinnt der spezifischste (tiefste) Konto-
     * Vertrag: Verträge werden über die Kette von unten (self → root)
     * gesucht, erster Treffer wins.
     */
    private static Map<Id, List<Rahmenvertrag__c>> contractsByAccount() {
        if (!contractsByAccountLoaded) {
            contractsByAccountLoaded = true;
            contractsByAccountCache = new Map<Id, List<Rahmenvertrag__c>>();
            try {
                for (Rahmenvertrag__c v : [SELECT Id, Name, Kunde__c, Start_Datum__c, Ende_Datum__c,
                                                  Zugesagtes_Volumen_EUR__c, Gueltiger_Rabatt_Prozent__c,
                                                  Aktive_Stufe_Nr__c, Fehlbetrag_Bis_Naechste_Stufe_EUR__c
                                           FROM Rahmenvertrag__c
                                           WHERE Ende_Datum__c >= TODAY
                                           WITH SYSTEM_MODE]) {
                    if (!contractsByAccountCache.containsKey(v.Kunde__c)) {
                        contractsByAccountCache.put(v.Kunde__c, new List<Rahmenvertrag__c>());
                    }
                    contractsByAccountCache.get(v.Kunde__c).add(v);
                }
            } catch (QueryException e) {
                contractsByAccountCache = new Map<Id, List<Rahmenvertrag__c>>();
            }
            contractSoqlCount++;
        }
        return contractsByAccountCache;
    }

    /** Deckender laufender Vertrag für EIN Konto (509-Gate-Einstieg, ADR-6). */
    public static Rahmenvertrag__c findCoveringContract(Id accountId) {
        if (accountId == null) { return null; }
        // Kette von unten (self → root): erster Treffer = spezifischster Vertrag.
        Map<Id, Id> parents = parentMap();
        Id current = accountId;
        Integer guard = 0;
        while (current != null && guard < 100) {
            List<Rahmenvertrag__c> hits = contractsByAccount().get(current);
            if (hits != null && !hits.isEmpty()) { return hits[0]; }
            current = parents.get(current);
            guard++;
        }
        return null;
    }

    // ---------------------------------------------------------------- Recalc

    /**
     * Recalc für alle Verträge, die einen der betroffenen Konten (oder
     * dessen Ancestor-Kette) decken. Entry des Queueables.
     */
    public static void recalc(Set<Id> accountIds) {
        if (accountIds == null || accountIds.isEmpty()) { return; }
        Set<Id> ancestors = new Set<Id>();
        for (Id accId : accountIds) {
            ancestors.addAll(ancestorChain(accId));
        }
        if (ancestors.isEmpty()) { return; }

        // Eine SOQL: Kandidatenverträge (Kunde in der Ancestor-Kette).
        List<Rahmenvertrag__c> candidates = new List<Rahmenvertrag__c>();
        try {
            List<Id> accList = new List<Id>(ancestors);
            candidates = [SELECT Id, Name, Kunde__c, Start_Datum__c, Ende_Datum__c,
                                 Zugesagtes_Volumen_EUR__c, Erreichtes_Volumen_EUR__c,
                                 Aktive_Stufe_Nr__c, Gueltiger_Rabatt_Prozent__c,
                                 Fehlbetrag_Bis_Naechste_Stufe_EUR__c, Ist_Gefaehrdet__c
                          FROM Rahmenvertrag__c
                          WHERE Kunde__c IN :accList
                          WITH SYSTEM_MODE];
        } catch (QueryException e) {
            return; // Objekt/Felder nicht sichtbar → Recalc inaktiv (Haus 509)
        }
        contractSoqlCount++;
        if (candidates.isEmpty()) { return; }

        Set<Id> contractIds = new Set<Id>();
        List<Rahmenvertrag__c> active = new List<Rahmenvertrag__c>();
        Date today = System.today();
        for (Rahmenvertrag__c v : candidates) {
            contractIds.add(v.Id);
            // ADR-9: abgelaufene Verträge überspringen → Summen frieren ein.
            if (v.Ende_Datum__c != null && v.Ende_Datum__c >= today) {
                active.add(v);
            }
        }
        if (active.isEmpty()) { return; }

        // Eine Stufen-SOQL + eine Ausnahme-SOQL für alle Kandidaten.
        Map<Id, List<Rahmenvertrag_Stufe__c>> stufenByContract =
            loadStufen(contractIds);
        Map<Id, List<Rahmenvertrag_Ausnahme__c>> ausnahmenByContract =
            loadAusnahmen(contractIds);

        List<Rahmenvertrag__c> toUpdate = new List<Rahmenvertrag__c>();
        for (Rahmenvertrag__c v : active) {
            if (recalculatedThisTx.contains(v.Id)) { continue; }
            Boolean changed = applyRecalc(v, stufenByContract, ausnahmenByContract, today);
            if (changed) {
                toUpdate.add(v);
            }
        }
        if (!toUpdate.isEmpty()) {
            try {
                Database.update(toUpdate, false, System.AccessLevel.SYSTEM_MODE);
                updateCount += toUpdate.size();
                for (Rahmenvertrag__c v : toUpdate) {
                    recalculatedThisTx.add(v.Id);
                }
            } catch (Exception e) {
                System.debug('[SCRUM-562] Recalc-Update fehlgeschlagen: ' + e.getMessage());
            }
        }
    }

    /**
     * Recalc-Einzelvertrag: berechnet alle Systemfelder und meldet, ob sich
     * etwas geändert hat. Nur bei Änderung wird geschrieben (historieneutral,
     * kein Trigger-Rauschen; ADR-7: Recalc erzeugt keine Historiezeilen —
     * der Vertrag-Trigger trackt nur Bedingungsfelder, die hier nie angetastet
     * werden).
     */
    private static Boolean applyRecalc(Rahmenvertrag__c v,
                                       Map<Id, List<Rahmenvertrag_Stufe__c>> stufenByContract,
                                       Map<Id, List<Rahmenvertrag_Ausnahme__c>> ausnahmenByContract,
                                       Date today) {
        Decimal previousErreicht = (v.Erreichtes_Volumen_EUR__c == null) ? 0 : v.Erreichtes_Volumen_EUR__c;
        // Number-Felder sind in Apex Decimal — intValue() fuer Integer-Vergleich
        Integer previousStufe = (v.Aktive_Stufe_Nr__c == null) ? 0 : v.Aktive_Stufe_Nr__c.intValue();
        Decimal previousRabatt = v.Gueltiger_Rabatt_Prozent__c;
        Decimal previousGap = v.Fehlbetrag_Bis_Naechste_Stufe_EUR__c;
        Boolean previousRisk = v.Ist_Gefaehrdet__c;

        Decimal erreicht = computeErreichtes(v, ausnahmenByContract, today);
        v.Erreichtes_Volumen_EUR__c = erreicht;
        applyLevel(v, stufenByContract.containsKey(v.Id) ? stufenByContract.get(v.Id) : new List<Rahmenvertrag_Stufe__c>(), erreicht);
        v.Ist_Gefaehrdet__c = computeRisk(v, today);

        return erreicht != previousErreicht
            || (v.Aktive_Stufe_Nr__c == null ? 0 : v.Aktive_Stufe_Nr__c.intValue()) != previousStufe
            || v.Gueltiger_Rabatt_Prozent__c != previousRabatt
            || v.Fehlbetrag_Bis_Naechste_Stufe_EUR__c != previousGap
            || v.Ist_Gefaehrdet__c != previousRisk;
    }

    private static Map<Id, List<Rahmenvertrag_Stufe__c>> loadStufen(Set<Id> contractIds) {
        Map<Id, List<Rahmenvertrag_Stufe__c>> result = new Map<Id, List<Rahmenvertrag_Stufe__c>>();
        try {
            List<Id> ids = new List<Id>(contractIds);
            for (Rahmenvertrag_Stufe__c s : [SELECT Id, Vertrag__c, Stufe_Nr__c, Schwelle_EUR__c, Rabatt_Prozent__c
                                             FROM Rahmenvertrag_Stufe__c
                                             WHERE Vertrag__c IN :ids
                                             WITH SYSTEM_MODE]) {
                if (!result.containsKey(s.Vertrag__c)) {
                    result.put(s.Vertrag__c, new List<Rahmenvertrag_Stufe__c>());
                }
                result.get(s.Vertrag__c).add(s);
            }
        } catch (QueryException e) {
            result = new Map<Id, List<Rahmenvertrag_Stufe__c>>();
        }
        return result;
    }

    private static Map<Id, List<Rahmenvertrag_Ausnahme__c>> loadAusnahmen(Set<Id> contractIds) {
        Map<Id, List<Rahmenvertrag_Ausnahme__c>> result = new Map<Id, List<Rahmenvertrag_Ausnahme__c>>();
        try {
            List<Id> ids = new List<Id>(contractIds);
            for (Rahmenvertrag_Ausnahme__c x : [SELECT Id, Vertrag__c, Account__c
                                                FROM Rahmenvertrag_Ausnahme__c
                                                WHERE Vertrag__c IN :ids
                                                WITH SYSTEM_MODE]) {
                if (!result.containsKey(x.Vertrag__c)) {
                    result.put(x.Vertrag__c, new List<Rahmenvertrag_Ausnahme__c>());
                }
                result.get(x.Vertrag__c).add(x);
            }
        } catch (QueryException e) {
            result = new Map<Id, List<Rahmenvertrag_Ausnahme__c>>();
        }
        return result;
    }

    /** Summe der Won-Chancen der gedeckten Konten im Term (ein Aggregate je Vertrag). */
    private static Decimal computeErreichtes(Rahmenvertrag__c v,
                                             Map<Id, List<Rahmenvertrag_Ausnahme__c>> ausnahmenByContract,
                                             Date today) {
        if (v.Start_Datum__c == null || v.Ende_Datum__c == null) { return 0; }
        // gedeckte Konten = Teilbaum(Kunde) minus Teilbäume ausgeschlossener Konten (ADR-3)
        Set<Id> covered = subtree(v.Kunde__c);
        List<Rahmenvertrag_Ausnahme__c> ausnahmen = ausnahmenByContract.containsKey(v.Id)
            ? ausnahmenByContract.get(v.Id) : new List<Rahmenvertrag_Ausnahme__c>();
        for (Rahmenvertrag_Ausnahme__c x : ausnahmen) {
            if (x.Account__c == null) { continue; }
            for (Id exclId : subtree(x.Account__c)) {
                covered.remove(exclId);
            }
        }
        if (covered.isEmpty()) { return 0; }
        Decimal sum = 0;
        List<Id> coveredList = new List<Id>(covered);
        try {
            for (AggregateResult ar : [SELECT SUM(Amount) s
                                       FROM Opportunity
                                       WHERE IsWon = true
                                         AND AccountId IN :coveredList
                                         AND CloseDate >= :v.Start_Datum__c
                                         AND CloseDate <= :v.Ende_Datum__c
                                       WITH SYSTEM_MODE]) {
                Decimal val = (Decimal) ar.get('s');
                sum = (val == null) ? 0 : val;
            }
        } catch (QueryException e) {
            sum = 0;
        }
        aggregateSoqlCount++;
        return sum;
    }

    /**
     * Levelermittlung: aktive Stufe = höchste Stufe (max Stufe_Nr) mit
     * Schwelle <= Erreichtes; Gap = niedrigste nicht erreichte Schwelle
     * (0 auf höchster Stufe). Stufe_Nr ist Number(3,0) → Decimal-Vergleich.
     */
    private static void applyLevel(Rahmenvertrag__c v, List<Rahmenvertrag_Stufe__c> stufen, Decimal erreicht) {
        v.Aktive_Stufe_Nr__c = 0;
        v.Gueltiger_Rabatt_Prozent__c = null;
        v.Fehlbetrag_Bis_Naechste_Stufe_EUR__c = null;
        if (stufen.isEmpty()) { return; }
        Decimal bestNr = null;
        Decimal bestRabatt = null;
        Decimal minAbove = null;
        for (Rahmenvertrag_Stufe__c s : stufen) {
            Decimal schwelle = (s.Schwelle_EUR__c == null) ? 0 : s.Schwelle_EUR__c;
            Decimal nr = (s.Stufe_Nr__c == null) ? 0 : s.Stufe_Nr__c;
            if (schwelle <= erreicht) {
                if (bestNr == null || nr > bestNr) {
                    bestNr = nr;
                    bestRabatt = s.Rabatt_Prozent__c;
                }
            } else {
                if (minAbove == null || schwelle < minAbove) { minAbove = schwelle; }
            }
        }
        if (bestNr != null) {
            v.Aktive_Stufe_Nr__c = Integer.valueOf(bestNr);
            v.Gueltiger_Rabatt_Prozent__c = bestRabatt;
            v.Fehlbetrag_Bis_Naechste_Stufe_EUR__c = (minAbove == null) ? 0 : (minAbove - erreicht);
        } else {
            // keine Stufe erreicht (alle Schwellen > 0): Gap zur ersten Stufe
            v.Fehlbetrag_Bis_Naechste_Stufe_EUR__c = minAbove;
        }
    }

    /** ADR-11 v2: Gefährdung = Term-Mitte erreicht UND Erreichtes UNTER der
     *  Konfig-Schwelle (Default 40 %) der Zusage — Schwelle ueber die
     *  zentrale Lesestelle atRiskFraction(). */
    public static Boolean computeRisk(Rahmenvertrag__c v, Date today) {
        if (v.Start_Datum__c == null || v.Ende_Datum__c == null) { return false; }
        if (today < v.Start_Datum__c || today > v.Ende_Datum__c) { return false; }
        Integer totalDays = v.Start_Datum__c.daysBetween(v.Ende_Datum__c);
        Date mitte = v.Start_Datum__c.addDays(Integer.valueOf(totalDays / 2));
        if (today < mitte) { return false; }
        Decimal zugesagt = (v.Zugesagtes_Volumen_EUR__c == null) ? 0 : v.Zugesagtes_Volumen_EUR__c;
        Decimal erreicht = (v.Erreichtes_Volumen_EUR__c == null) ? 0 : v.Erreichtes_Volumen_EUR__c;
        return erreicht < atRiskFraction() * zugesagt;
    }

    // ---------------------------------------------------------------- Aufloesung (geteilt)

    /**
     * Manager-Aufloesung Haus-Kette (555 ADR-3): Mapping
     * (DiscountApprovalManager__c Rep__c→Manager__c) → User.ManagerId →
     * null. Geteilt zwischen den Warnbatches (Empfaenger) und dem
     * Vertrag-Handler (Renewal-Gate-Identitaet) — eine Quelle, kein Drift.
     * Eine SOQL je Aufruf-Kontext (Mapping-cache aus 509 + User-SOQL).
     */
    public static Map<Id, Id> resolveManagerIds(Set<Id> userIds) {
        Map<Id, Id> result = new Map<Id, Id>();
        if (userIds == null || userIds.isEmpty()) { return result; }
        Map<Id, Id> mapped;
        try {
            mapped = DiscountApprovalService.loadMappings(userIds);
        } catch (QueryException e) {
            // Mapping-Objekt fuer den laufenden User nicht sichtbar →
            // ADR-8-Fallback: Identität nicht auflösbar (Begruendungspflicht
            // bleibt). Der Mechanismus darf fremde DML nie brechen (Haus 509).
            mapped = new Map<Id, Id>();
        }
        // Defensive: loadMappings kann null liefern (509-Cache: ein frueherer
        // Call mit leerem/fehlgeschlagenem Set setzt mappingsLoaded=true ohne
        // Cache-Befuellung — Laufzeit-Befund 24.12., NPE-Kette).
        if (mapped == null) { mapped = new Map<Id, Id>(); }
        List<Id> ids = new List<Id>(userIds);
        for (User u : [SELECT Id, ManagerId FROM User WHERE Id IN :ids]) {
            Id mgr = mapped.containsKey(u.Id) ? mapped.get(u.Id) : u.ManagerId;
            if (mgr != null) { result.put(u.Id, mgr); }
        }
        return result;
    }
}
