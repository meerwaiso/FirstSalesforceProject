# SCRUM-507 — Architectur-Design: Monatliche Provisionsabrechnung

Author: architect-agent · Stand: 2026-12-05 · Basis: origin/master @ 6158a0a, Test-Org-Messungen vom 2026-12-05 (Belege in `docs/SCRUM-507-notizen.md`)

## Ziel

Ein Apex-Engine-Strang erzeugt aus gewonnenen Deals (IsWon) pro Vertriebler und Monat genau eine Provisionsabrechnung mit gestuften Raten (Quartalsziel-Schwelle, produktfamilienabhängig), Rep-Splits, Clawbacks und managerseitiger Freigabe und Sperre nach Freigabe — sichtbar nur für Rep (eigene), Manager (Team), Sales Ops (Konfiguration) und Finance (alle + Übersicht).

## Messwerte, die das Design tragen (Test-Org, 2026-12-05)

| Befund | Messung | Konsequenz |
|---|---|---|
| OpportunityLineItem | 0 Zeilen (177 Opportunities) | Line-Item-Produktfamilie im Org faktisch ungenutzt → Hauptpfad: Familienfeld am Deal (OP1) |
| Product2 / Pricebook2 | 26 / 2 Zeilen, Product2.Family existiert | OLI-Zweig bleibt als ADR-Variante dokumentiert, ist aber ohne Deal-Positionen nicht testbar |
| Opportunity | kein Family-/Product-Feld (describe) | neues Deal-Feld `Commission_Product_Family__c` nötig (OP1-Hauptpfad) |
| User.ManagerId | 0 User gesetzt | Rollen-/Manager-Hierarchie ist in Test-Org kein existierender Diskriminator (OP2) |
| Role | nicht SOQL-querybar; SCRUM-457: Rollen unbesetzt | Sharing verlässt sich NICHT auf Role Hierarchy |
| Aktive User | nur Admins/Integration/Chatter — keine Standard-User | AC10-Negativtest: Tester legt Rep-/Manager-/Finance-User an (User-DML in Test, eigene Transaktion von Business-DML — Haus-Regel) |
| apiVersion | 63.0 (Haus) | alle Metafiles 63.0 |
| CRON-Slots | 2=388, 3=504, 6=overdue belegt | Monatsscheduler: `0 0 4 1 * ?` (4 Uhr) |

## Datenmodell (API-Namen: Architect-Entscheidung; apiVersion 63.0)

### 1. `Commission_Statement__c` — Label „Provisionsabrechnung"
| Feld | Typ | Notes |
|---|---|---|
| Rep__c | Lookup(User), required | Empfänger; OwnerId wird auf Rep gesetzt (Engine) |
| Period_Month__c | Date, required | 1. Tag des Abrechnungsmonats |
| Rep_Period_Key__c | Formula(Text), External ID + Unique | `Rep__c & "-" & TEXT(Period_Month__c)` — Upsert-Idempotenz, „genau eine Abrechnung pro Rep/Monat" (AC1/AC12) |
| Status__c | Picklist, default `Draft` | API-Werte `Draft` / `Approved`; Labels „Offen"/„Freigegeben" |
| Approved_By__c | Lookup(User) | nur über Freigabe-Service schreibbar (Trigger-Guard) |
| Approved_Date__c | DateTime | dito |
| Total_Commission__c | Currency(16,2) | Rollup aus Lines (Trigger) |
| Team_Name__c | Text | zur Erzeugung gesetzt; Quelle je OP2-Entscheidung (Vorschlag: User.Role.Name, sonst „Ohne Team") |
| OWD | Private | Org-Schritt, Read-back via Setup (PermissionsSettings nicht SDR-retrievable) |

### 2. `Commission_Statement_Line__c` — Label „Provisionsposition"
| Feld | Typ | Notes |
|---|---|---|
| Statement__c | Lookup(Statement), required | Lines erben die Freigabe NICHT mehr (Lookup statt MasterDetail — User-Entscheidung 2026-12-05): OwnerId = Rep, Manager-Read-Share-Zeilen injiziert die Engine; Löschen bei Neuberechnung = delete+insert |
| Rep__c | Lookup(User), required | denormalisiert für Aggregation/Reports |
| Deal__c | Lookup(Opportunity), required | |
| Deal_Number__c | Text | Kopie bei Erzeugung (AC1-Anzeige; unabhängig von OpportunityNumber-Verfügbarkeit) |
| Close_Date__c | Date | Kopie des Deal-Close-Datums |
| Product_Family__c | Text | leer = Defaultsatz |
| Line_Type__c | Picklist | `Commission` / `Clawback` (Labels „Provision"/„Rückgabe") |
| Share_Percent__c | Percent(5,2) | Rep-Anteil (bzw. Original-Anteil bei Clawback) |
| Rate__c | Percent(5,2) | angewandter Satz — pro Zeile genau einer (Schwellen-Split, unten) |
| Share_Amount__c | Currency(16,2) | qualifizierte Umsatzposition dieser Zeile |
| Commission_Amount__c | Currency(16,2) | = Share_Amount × Rate; Clawback negativ |

**Schwellen-Split (AC1+AC2):** Ein Deal, der die Quartalsziele-Schwelle kreuzt, erzeugt zwei Zeilen (Unter- und Über-Schwelle-Anteil). Damit hat jede Zeile genau einen „angewandten Satz" (AC1) und die AC2-Stückliste (20.000@5 % + 30.000@8 %) ist 1:1 darstellbar. AC4 (mehrere Familien → getrennte Zeilen) nutzt denselben Mechanismus.

### 3. `Rep_Quarterly_Target__c` — Label „Vertriebler-Ziel pro Quartal"
Rep__c (Lookup(User), required) · Quarter_Year__c (Number(4,0)) · Quarter_Number__c (Number(2,0), 1–4) · Target_Amount__c (Currency(16,2)) · Quarter_Label__c (Formula: `Quarter_Year__c & "-Q" & Quarter_Number__c`) · Unique_Key__c (Formula, External ID + Unique: Rep+Quartal) — Pflege per Upsert, Duplikatschutz auf Platform-Ebene.

### 4. `Commission_Rate__c` — Label „Provisionssatz"
Rep__c (Lookup, required) · Quarter_Year__c · Quarter_Number__c · Product_Family__c (Text; Literal `Standard` = Defaultsatz des Rep/Quartals) · Base_Rate__c (Percent(5,2)) · Above_Target_Rate__c (Percent(5,2)) · Unique_Key__c (Formula External ID: Rep+Quartal+Familie).
**Interpretation (ADR-4):** Das Ziel zählt quartalsweit über alle Familien hinweg; jede Familiensatz-Zeile trägt eigenen Base- und Above-Target-Satz. Die AC2-Rechnung bleibt identisch, wenn nur die Defaultsatz-Zeile gepflegt ist.

### 5. `Deal_Commission_Split__c` — Label „Deal-Aufteilung"
Opportunity__c (Lookup(Opportunity), required) · Rep__c (Lookup(User), required) · Share_Percent__c (Percent(5,2), required, > 0).
Summen=100-Prüfung: Before-Trigger validiert die Summe aller Splits des Deals bei Insert/Update (addError mit Deal-Nummer und Summe — AC6-Wortlautanforderung); After-Handler setzt/entfernt den Issue-Flag am Deal (AC6 „nicht still verworfen"). Löschen eines Splits ist erlaubt → Deal wird dann als „nicht abrechenbar" geflaggt statt blockiert.

### 6. `Commission_Event__c` — Label „Provisions-Ereignis" (technisches Objekt, Architect-Zusatz — ADR-6)
Warum: Das Current State trägt kein Storno-/Kürzungs-Datum; das 90-Tage-Fenster (AC7) braucht den Ereignis-Zeitpunkt.
Deal__c (Lookup(Opportunity), required) · Rep__c (Lookup(User), required — aus Splits zum Ereigniszeitpunkt) · Event_Type__c (Picklist `Cancelled` / `Reduced`) · Previous_Amount__c / New_Amount__c (Currency(16,2), Deal-Beträge) · CreatedDate = Ereigniszeitpunkt (system).
Beschreibung durch `OpportunityCommissionTrigger` (After Update: Stage-Wechsel von Won auf gecancelt/verloren ODER Amount gesunken, wenn CloseDate ≤ 90 Tage zurück). **Rekursions-Guard** im Handler (Haus-Pattern).

### 7. Opportunity-Felder (2 — PO-Kommentar 24328 „any new field on Opportunity")
- `Commission_Product_Family__c` — Text(40), optional. Pflege: Sales Ops. Read: Rep, Manager, Sales Ops, Finance. *(OP1-Hauptpfad; bei OP1=Line-Items entfällt das Feld — ADR-2.)*
- `Commission_Issue_Reason__c` — Text(255), vom System gesetzt („Split fehlt", „Split ergibt 80 %"), bei Validität cleared. Edit-FLS für Sales Ops (gemessene Regel: Trigger-DML läuft im FLS-Modus des acting Users — SCRUM-505/459), Read für alle Rollen der CRUD-Matrix.
- ListView „Nicht abrechenbare Deals" (Filter: IsWon = true, Commission_Issue_Reason__c ≠ null) → AC6-„listed for Sales Operations" als Repo-Artefakt (`objects/Opportunity/listViews/`).

## Komponenten (Build-Plan)

```
force-app/main/default/
├── objects/
│   ├── Commission_Statement__c/        (Objekt + Felder, s.o.)
│   ├── Commission_Statement_Line__c/
│   ├── Rep_Quarterly_Target__c/
│   ├── Commission_Rate__c/
│   ├── Deal_Commission_Split__c/
│   ├── Commission_Event__c/
│   └── Opportunity/fields/Commission_Product_Family__c.field-meta.xml
│       Opportunity/fields/Commission_Issue_Reason__c.field-meta.xml
│       Opportunity/listViews/Nicht_Abrechenbare_Deals.listView-meta.xml
├── classes/
│   ├── CommissionSplitTrigger.cls      + CommissionSplitHandler.cls
│   ├── OpportunityCommissionTrigger.cls + OpportunityCommissionHandler.cls
│   ├── CommissionStatementLockTrigger.cls   (Lock-Guard Statement+Lines, AC9)
│   ├── CommissionStatementLineTrigger.cls   (Total-Rollup, After DML/Undelete)
│   ├── CommissionStatementService.cls       (Engine: calculate/regenerate/approve)
│   ├── CommissionStatementRebuilder.cls     (Batchable, Chunk 200 Reps, runOnce())
│   ├── CommissionStatementScheduler.cls     (global, CRON 0 0 4 1 * ? — Org-Schritt!)
│   └── CommissionApprovalController.cls     (@AuraEnabled approve/regenerate)
├── lwc/
│   ├── commissionStatementActions/     (Record Page: „Freigeben" für Manager, „Neu berechnen" für Sales Ops)
│   └── commissionFinanceOverview/      (AC11: Team×Monat-Summen + Delta zum Vormonat, 12 Monate)
├── permissionsets/
│   ├── SCRUM507_CommissionRep.permissionset-meta.xml
│   ├── SCRUM507_CommissionManager.permissionset-meta.xml
│   ├── SCRUM507_CommissionSalesOps.permissionset-meta.xml
│   ├── SCRUM507_CommissionFinance.permissionset-meta.xml
│   └── SCRUM507_CommissionAdmin.permissionset-meta.xml
└── tabs/ (falls Finance-Übersicht als Tab — Org-Step optional)
```

Keine Flows, keine Profiles, keine Layouts im Repo (Classic-Layouts nur falls House es verlangt — Record Pages = Org-Schritt/LWC-Placement).

## Engine-Algorithmus (Kern von `CommissionStatementService.calculate`)

1. **Eingabe:** Rep-Menge + Monat M (+ Quartal Q von M).
2. **Quellen bulk：** alle Splits, Targets, Rates, Events und Won-Deals der relevanten Reps via Map-Queries — **kein SOQL in Loops** (Governor).
3. **Sortierung:** Won-Deals pro Rep nach (CloseDate, Id) — Tie-break ist **Id**, nicht „neuester" (Haus-Lektion SCRUM-476: Id-Reihenfolge ≠ Erstellungsreihenfolge; Spec, Fixture und Test müssen „higher Id wins" sagen).
4. **Gestufte Kalkulation:** kumulierter qualified sales = Summe der Rep-Anteile aller Won-Deals in Q bis (und inkl.) der Deal. Pro Deal: Anteil unter Schwelle × Base_Rate (der Familie), Anteil über Schwelle × Above_Target_Rate → bei Schwellenkreuzung zwei Zeilen. Anteil eines Deals = Deal.Amount × Share_Percent/100 (Rep-Anteil zählt zum eigenen Ziel, nicht zum Deal-Owner — AC3).
5. **Clawbacks (AC7 + OP3):** Ereignis in M auf Deal aus früherem Monat M′:
   - Statement(M′) **Approved** → Negativzeile (`Clawback`) in Statement(M): Streichbetrag × Satz der Originalzeile (Cancelled: voller Streichbetrag; Reduced: Differenz).
   - Statement(M′) **Draft** → keine Negativzeile; M′ wird neu berechnet (Originalzeile verschwindet/verkleinert) — sonst zählt der Betrag doppelt (PO-Regel OP3, ausstehende User-Bestätigung).
   - Ereignis > 90 Tage nach CloseDate → ignorieren.
6. **Write:** Statement per **Upsert** auf Rep_Period_Key__c (idempotent bei überlappenden Läufen, AC12), Lines per **delete + insert** (deterministisch, keine Duplikate), Total per Rollup-Trigger. Approved Statements werden nie angefasst (Lock-Guard + Service überspringt sie).
7. **approve(statementId):** Prüfung (a) Caller ist Manager des Reps (User.ManagerId — OP2), (b) Status Draft, (c) sonst abweichende Meldung („Bereits freigegeben"/„Kein Manager zugeordnet"). Write setzt Approved_By/Date/Status im statischen Bypass-Context (der einzige writes, der den Lock-Guard passiert).
8. **Regenerate (Sales Ops):** nur bei Status Draft erlaubt; ruft calculate für den Monat der Abrechnung.

## ADRs (Flow-vs-Apex u.a.)

1. **Apex, kein Flow** (Haus-Default für nicht-triviale Logik): gestufte Raten mit quartalsweisem Kumulativ-Schwellenwert, Split-Aggregation, Clawback-Zuordnung, Lock-Semantik „auch für Admins" und AC12-Bulkification (200 Deals gleichzeitig) sind genau das Branching-/Bulk-Profil, für das Flows hier wiederholt Deploy-/Skema-Probleme gemacht haben. Ein Flow-Scheduler + Formeln können den Schwellen-Split und den Lock-Guard nicht ausdrücken.
2. **Produktfamilie deal-level (Hauptpfad) statt Line-Items:** OLI-Zahlen im Test-Org = 0; ohne Deal-Positionen ist weder AC4 testbar noch produktiv relevant. Variante B (Familie aus OLI→PricebookEntry→Product2.Family) bleibt im Code als Strategie-Schicht dokumentiert: `Commission_Product_Family__c` am Deal ist die einzige Quelle; falls OP1 auf Line-Items fällt, liest die Engine stattdessen OLIs und splittet pro Familie — Datenmodell (Rate-Zeilen pro Familie) bleibt identisch, nur die Deal→Familie-Auflösung wechselt. **OP1 ist damit der einzige echte Design-Zweig.**
3. **Sharing ohne Role Hierarchy:** OWD Private, Statement-Owner = Rep, Manager-Zugriff über `Commission_Statement__Share`-Zeilen (RowCause Manual, AccessLevel **Edit** — die Freigabe ist ein Edit-Vorgang) auf User.ManagerId, gefüllt von der Engine bulkified. **Seit der MDT→Lookup-Umstellung (User-Entscheidung 2026-12-05) erben die Lines die Freigabe des Statements NICHT mehr** — die Engine setzt auf jeder Line `OwnerId = Rep` und injiziert zusätzlich `Commission_Statement_Line__Share`-Zeilen (AccessLevel **Read**) für den Manager. Finance via View All (PS). Role Hierarchy ist in Test-Org gemessen leer (0 User mit Manager/Role) und würde AC10/AC9 ohne Org-Setup-Step unverifizierbar machen. **OP2:** User bestätigt, ob ManagerId die Team-Struktur trägt (Vorschlag: ja) — dann genügt „ManagerId pflegen" als Org-Schritt; falls eine eigene Team-Objektstruktur gewünscht ist, wird der Share-Injector auf deren Quelle umgebogen (isolierte Anpassung nur an dieser einen Stelle).
4. **Ziel quartalsweit über Familien:** siehe Datenmodell #4 — AC2 bleibt deckungsgleich. PO-Meldung erforderlich (Interpretation, nicht Blocker).
5. **Approval-Lock als Trigger-Guard, nicht FLS:** AC9 verlangt Lock „for every user, including an administrator" → muss eine Business Rule sein. `CommissionStatementLockTrigger` (Before Update/Delete auf Statement und Line) lehnt jede Änderung ab, solange Status=Approved, außer dem Service-Write (statisch). FLS bleibt für die Approval-Felder **editable=true in der Manager-PS**, weil gemessen wurde, dass DML im FLS-Modus des acting Users läuft (SCRUM-505/459) — die Semantik „nie als normaler Feld-Edit" erzwingt der Guard, nicht FLS.
6. **6. technisches Objekt `Commission_Event__c`:** der PO-Namensraum nennt fünf Objekte; das Ereignis-Objekt ist eine Architect-Zusatzentscheidung mit Messbegründung (Current State enthält kein Storno-Datum; Alternative Field History Tracking ist bei Standard-Objekten nicht Quelle-deployable und im Test-Org ein Org-Step). PO-Sichtigung im Kommentar, kein Veto-Problem: Objekt ist rein technisch (keine Business-Fields für User-Pflege).
7. **AC11 als LWC statt nativem Report:** ein Report kann das Monat-zu-Monat-Delta nicht berechnen (keine Previous-Period-Referenz über Zeilen). `commissionFinanceOverview` (Apex-Aggregation, 12 Monate, Gruppe Team) erfüllt die AC wörtlich und ist unit-testbar. Falls Finance zwingend einen Report-Export will: Haus-Pattern reportType+report (SCRUM483) als Zusatz — offener Punkt, nicht blockierend.
8. **Erzeugung (OP4-Vorschlag):** Scheduler `0 0 4 1 * ?` (1. eines Monats, 04:00 — freier Slot) erzeugt für den Vormonat; manuelle Neuberechnung über LWC-Button (Sales Ops PS) solange Draft. Scheduler-Registrierung = Org-Schritt (System.schedule), Haus-Pattern SCRUM-504.

## Permission-Set-Design (5 PS, Haus-Form SCRUM378; nie Profile)

| PS | Objekte (CRUD) | FLS-Schwerpunkte |
|---|---|---|
| SCRUM507_CommissionRep | Statement/Line/Event: Read nur | alle Statement-/Line-Felder readable; **kein** Edit/Create/Delete (systemgeneriert) |
| SCRUM507_CommissionManager | Statement/Line: Read (+ Share-Edit via Engine) | Approved_By__c/Approved_Date__c readable **und editable** (Write nur über Guard); Rest readable; Opp-Felder readable |
| SCRUM507_CommissionSalesOps | Target/Rate/Split: C/R/U/D; Event: C/R; Statement/Line: Read; Opp-Felder: Edit (Commission_Product_Family__c, Commission_Issue_Reason__c) | alle neuen Felder editierbar; LWC-Buttons serverseitig gegen diese PS geprüft |
| SCRUM507_CommissionFinance | Statement/Line/Event: Read + **View All** auf Statement/Line/Event | alle Felder readable; kein Edit; Zugriff auf Finance-Overview-LWC |
| SCRUM507_CommissionAdmin | alles C/R/U/D + View All | volle FLS — **aber** AC9-Lock gilt durch Trigger-Guard unabhängig von FLS |

Zusätzlich in allen PS: App-Tab-Sichtbarkeit für die Objects (Record-Type-unabhängig; House: tabs/ oder App-Bindung im Org).
**Zuweisungs-Regel (Haus, 6× verpasst):** PS deployen ist die halbe Arbeit — Developer weist sie in Test-Org dem CLI-Ziel-User UND dem menschlichen Test-Konto zu, liest `PermissionSetAssignment` zurück und posted die Liste in den Handoff-Kommentar.

## Sharing-Modell

- OWD **Private** auf allen 6 Objekten (Org-Step Test-Org + Prod, Read-back via Setup-Seite; PermissionsSettings nicht SDR-retrievable).
- Statement-Owner = Rep (Engine setzt OwnerId; Batch läuft im System-Kontext → Owner-Zuweisung an beliebige User möglich).
- Manager: Engine insertet Share-Zeilen (Edit) je Statement → ManagerId des Reps; bulkified pro Chunk.
- Finance: View All (PS) — keine Share-Zeilen nötig.
- Lines: **Lookup(Statement)** → erben die Freigabe NICHT mehr (MDT→Lookup, User-Entscheidung 2026-12-05). OwnerId = Rep; die Engine injiziert `Commission_Statement_Line__Share`-Zeilen (Read) für den Manager.
- Sharing Rules: keine vorgesehen (OP2).
- **Kein Impact** auf bestehende Objekte außer den zwei neuen Opportunity-Feldern (FLS wie oben) — bestehende Profile unberührt.

## Governor-Limits & AC12

- Alle Engine-Queries vor der Schleife, Map-Zugriffe innen; kein SOQL/DML in Loops.
- Rebuilder chunkt nach Reps (Chunk 200, Haus-Template 413/403); pro Chunk ≤ 200 Statements + Lines — DML-Limit 10k sicher.
- 200 Deals zum Quartalsende (AC12): Ein Lauf = ein Batch; Upsert auf Unique External ID verhindert Dubletten auch bei überlappenden Läufen; delete+insert Lines macht Summen deterministisch (Total = Summe Zeilen, im Test zu asserten).
- Runden:pro Zeile `setScale(2)` (Half Up, weg von Null); Total = exakte Summe der gerundeten Zeilen. AC2-Zahlen sind ohne Rundung exakt.
- Trigger-Rekursion: OpportunityCommissionHandler setzt nur Events (kein Deal-Write) → keine eigene Rekursion; Split-Handler schreibt Deal-Flags →statischer Guard gegen Wiedereintritt (Haus-Pattern).

## Technische Akzeptanzkriterien (zusätzlich zu AC1–12)

- T1: Upsert-Idempotenz — zweimaliger Lauf für denselben Rep/Monat erzeugt genau ein Statement (Rep_Period_Key__c Unique).
- T2: Lock-Guard — DML auf Approved Statement/Line durch Admin läuft in addError („Abgeschlossen — gesperrt"); Freigabe-Write ist der einzige Pfad.
- T3: Split-Validierung — Summe ≠ 100 beim Speichern → addError mit Deal-Nummer + Summe (AC6-Wortlaut); Won-Deal ohne gültigen Split trägt Commission_Issue_Reason__c und erscheint in der ListView.
- T4: Clawback-Fenster — Ereignis am Tag 91 nach CloseDate erzeugt keine Negativzeile; Tag 89 schon.
- T5: Tie-break — bei zwei Deals gleichem CloseDate gewinnt die higher Id bei der Schwellenzuordnung (Test benennt das explizit).
- T6: Rounding — Summenidentität Total == Σ Lines auf den Cent (AC12).
- T7: FLS-Negativtest (AK10): runAs Rep sieht fremdes Statement nicht (Share-Abwesen), runAs Finance mit View All sieht alle; runAs Sales Ops kann Targets pflegen, Statement nicht editieren.
- Testdaten = AC2 (Ziel 100.000; 5 %/8 %; 80.000 erreicht; Deal 50.000 → 3.400) verbindlich in Rebuilder-Test UND E2E-Spec wandern lassen.

## Org-Schritte (nicht CI-gated, mit Read-back im Handoff)

| # | Schritt | Wer | Read-back |
|---|---|---|---|
| S1 | OWD Private auf allen 6 neuen Objekten | Developer (Test-Org) / DevOps (Prod) | Setup-Seite + PermissionsSettings |
| S2 | `System.schedule('SCRUM-507 Commission monthly', '0 0 4 1 * ?', new CommissionStatementScheduler())` | Developer (Test) / DevOps (Prod) | AsyncApexJob nach erstem Fire (CronTrigger in Test-Org nicht querybar — Haus-Befund 505) |
| S3 | PS-Zuweisung: CLI-User + menschliches Test-Konto, 5 PS | Developer | PermissionSetAssignment-Liste im Handoff |
| S4 | Test-User für AC10 (Rep, Manager, Finance; ManagerId-Setzung) | Tester (Test-Org only) | User-Query im Test-Report |
| S5 | ManagerId-Pflege für echte User (sofern OP2 = ja) | User/HR — Org-Schritt, im Ticket benennen | User-Query ManagerId != null |

## Offene Punkte (Decision Gates — Design Freeze nach User-Antwort)

1. **OP1 Produktfamilie:** Messung OLI=0 → Vorschlag: deal-level `Commission_Product_Family__c` (Hauptpfad oben). Wenn User Line-Items will: ADR-2-Variante B, Datenmodell bleibt, nur die Deal→Familie-Auflösung wechselt; AC4-Testaufwand deutlich höher (Produkt+PBE+OLI-Fixtures). **Entscheidet: Data-Modell-Branch → muss vor Implementierungsstart geklärt sein.**
2. **OP2 Manager-Zuordnung:** Messung 0 User mit ManagerId, Roles leer → Vorschlag: Standard-User.ManagerId als Diskriminator + Share-Injection (S5). Alternative (eigenes Manager-Feld/Team-Objekt) wäre Redundanz zum Standardfeld. **Blockiert nur den Share-Injector-Detail, nicht das Objektmodell.**
3. **OP3 Clawback vs. Neuberechnung:** PO-Regel (unfreigegebener Monat → Neuberechnung, keine Negativzeile) ist mit AC7+AC8 konsistent und im Algorithmus (Schritt 5) eingebaut — User-Bestätigung ausstehend, aber kein Design-Zweig mehr.
4. **OP4 Erzeugung:** Monats-Scheduler + manuelle Neuberechnung (Vorschlag) — Bestätigung ausstehend, CRON-Zeile anpassbar.
5. **Nicht blockierend:** ADR-4 (Ziel quartalsweit über Familien) — PO-Sichtigung; ADR-7 (LWC statt Report für AC11) — PO-Sichtigung; Team_Name__c-Quelle hängt an OP2.