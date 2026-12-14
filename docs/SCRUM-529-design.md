# SCRUM-529 — Account Data Quality Score (0–100): Design & Build-Spec

Author: architect-agent · Survey-Stand: `origin/master` @ `6fccbc6`
House-Pattern-Quelle: **SCRUM-516 LeadScore** (identische Form: Score-Trigger,
Config-Objekt mit Gewichtung, Rebuilder-Backfill, Read/Config-PS-Paar) —
alles darin ist live in der Test-Org und wurde hier 1:1 übernommen.

## Ziel

Jeder Account trägt automatisch einen Datenqualitäts-Score 0–100 plus Liste der
fehlenden Elemente; Gewichtung nur für Sales Ops änderbar; Report „unvollständige
Accounts pro Owner, schlechtester zuerst"; einmaliger Backfill zum Go-live.

## Komponenten

### 1. Config-Objekt `Data_Quality_Config__c` (Single-Record-Konfiguration)

Pattern: `Lead_Score_Config__c` (SCRUM-516) / `Discount_Approval_Config__c` (487).

- `force-app/main/default/objects/Data_Quality_Config__c/Data_Quality_Config__c.object-meta.xml`
  — sharingModel **ReadWrite** (Haus 487/516: Record-Visibility ist nicht das
  Problem, FLS ist es; kein Sharing-Change an Standard-Objekten).
- 5 Number(3,0)-Felder, `required=false`, Default 20, Scale 0:
  - `Punkte_Branche__c`, `Punkte_Website__c`, `Punkte_Telefon__c`,
    `Punkte_Adresse__c`, `Punkte_Kontakt__c`
- **Kein Seed-Datensatz nötig**: der Service fällt ohne Config-Record auf die
  Defaults (20 je Element) zurück → Backfill läuft vor jeder Konfiguration.
  Sales Ops legt den Record beim ersten Ändern selbst an (Config-PS hat
  allowCreate, Haus 516).
- Konvention: genau ein Record, Name „Standard"; Service liest
  `[SELECT ... LIMIT 1]`.

### 2. Account-Felder

- `Data_Quality_Score__c` — Number(3,0), Default 0. Nur System schreibt.
- `Data_Quality_Luecken__c` — Text(255). Deutsche Labels der fehlenden
  Elemente, kommagetrennt (z. B. „Branche, Telefon, Rechnungsadresse").
  Leer wenn alle 5 Elemente vorhanden.
- `Data_Quality_Anzeige__c` — **Formel**-Text:
  `IF(Data_Quality_Score__c < 50, "UNVOELLLSTAENDIG", "")` — Haus 394:
  Text-Formularen **ohne `<length>`**, keine `precision`/`scale`.
  Schwelle 50 fest einprogrammiert (AC: „vorerst fest"; konfigurierbare
  Schwelle = eigenes Ticket, siehe Offene Punkte).

### 3. Trigger (Haus-Form: ein Trigger pro Concern, dünner Dispatcher)

- `AccountDataQualityTrigger` on Account (after insert, after update) —
  relevante Felder: Industry, Website, Phone, Street, City, PostalCode,
  Country (Old-vs-New-Vergleich bei Update) → `AccountDataQualityHandler.recompute(Set<Id>)`.
- `ContactDataQualityTrigger` on Contact (after insert, after update, after delete):
  - insert → `AccountId`
  - update → `Email` geändert **oder** `AccountId` geändert (old **und** new)
  - delete → `AccountId` aus `Trigger.old`
  → `AccountDataQualityHandler.recompute(Set<Id>)`.
  Koexistiert mit `ContactLeftGuardTrigger`, `LastRealContactDateTrigger`,
  `AccountLastContactEventTrigger` (eigene Concerns, eigene Trigger — Haus-Regel).
- `DataQualityConfigTrigger` on `Data_Quality_Config__c` (after insert, after update)
  — 1:1 Haus 516 `LeadScoreConfigTrigger`: Cache invalidieren +
  `Database.executeBatch(new AccountDataQualityRebuilder(), 200)` in try/catch
  (Speichern einer Config darf nie sterben; Reparatur = Rebuilder/Button).
  Bulkified: ein Batch pro Trigger-Durchlauf.

### 4. Classes

- `AccountDataQualityService` — **die einzige** definition der Score-Berechnung
  (Haus 516: „single definition, no drift"), `without sharing`, bulkified:
  - `loadOnce()` — per-Transaktions-Cache der 5 Gewichte (Haus 487/516-Form);
    liest Config unter FLS des ACTING users (gemessen 449/487/505): wirft nie,
    setzt `loadFailed`; bei `loadFailed` schreibt der Handler **keinen** Score
    und der Speichervorgang succeeds (Reparatur via Rebuilder). Ohne Record → Defaults.
  - Ein Aggregate-SOQL pro Chunk für die Kontakt-Bedingung:
    `SELECT AccountId, COUNT(Id) cnt FROM Contact WHERE AccountId IN :ids AND Email != null GROUP BY AccountId`
    (kein SOQL in Loops; 200er-Chunks).
  - Score = `round(100 * Sum(vorhandene Gewichte) / Sum(alle Gewichte))` (ADR-4).
  - Lücken-Liste aus denselben 5 Checks, deutsche Labels.
  - DML auf Account nur wenn Score oder Lücken wirklich ändern (Update-Storm-Dämpfung).
- `AccountDataQualityHandler` — Dispatcher (Trigger → Service), exceptions am
  niedrigsten gefangen (Haus 516 AC3-Hartregel: ein Account-/Kontakt-Speichern
  stirbt nie wegen Scoring).
- `AccountDataQualityRebuilder` — `Database.Batchable<SObject>, Stateful`,
  `without sharing`, QueryLocator über den **gesamten** Account-Bestand,
  Chunks à 200, je Chunk ein Service-Call (Haus 516/367). Idempotent und
  wiederholbar. Dienste als: Go-live-Backfill, Rebuild nach GewichtungÄnderung
  (ohnehin via Config-Trigger), manuelle Reparatur. Start: Anonymous Apex oder
  Custom Button (Haus 516) — Button optional, Anonymous reicht.

### 5. Layout & Tab

- Felder `Data_Quality_Score__c`, `Data_Quality_Luecken__c`,
  `Data_Quality_Anzeige__c` auf die Account-Layouts
  (`Account-Account Layout.layout-meta.xml` + `Account-Account (Sales) Layout.layout-meta.xml`;
  Marketing/Support optional — Repo deckt **nur Classic** ab, ⚠️ siehe Befund).
- `force-app/main/default/tabs/Data_Quality_Config__c.tab-meta.xml` (Haus:
  `Lead_Score_Config__c.tab-meta.xml`), Tab sichtbar nur via Config-PS (`tabSettings`).

### 6. Report `Kunden_Datenqualitaet` (reports/Sales/)

- reportType: standard **Account**-Report-Typ; `<scope>org</scope>` (source-persistabel, Haus 394).
- Filter: `Data_Quality_Score__c` lessThan 50; Spalten: Owner, Score,
  Lücken-Liste; Gruppierung nach Owner (`groupingsDown` ist FLAT, Haus 394),
  Sortierung Score **Asc** (schlechtester zuerst).
- ⚠️ **Column-API-Namen nicht raten** (Haus-Regel): Developer verifiziert mit
  `sf api request rest /services/data/v62.0/analytics/reportTypes/Account`
  (liefert jede Spalte incl. custom fields + scopeInfo).
- Report-**Level**-Sharing („wer darf öffnen") ist nicht in der Quelle → Org-Schritt (DevOps beim Release).

### 7. Permission Sets (Haus 516-Paar, nie Profile)

**`SCRUM529_AccountDataQuality_Read`** (alle Vertriebs-Nutzer):
- `Account.Data_Quality_Score__c` readable=true, **editable=false**
- `Account.Data_Quality_Luecken__c` readable=true, **editable=false**
- `Data_Quality_Config__c`: objectPermissions allowRead=true (Create/Edit/Delete false),
  alle 5 Gewicht-Felder readable=true, editable=false
  (R1/OP-1 Haus 516: Config-**Read** für alle mit Account-Zugriff, damit der
  Trigger nicht im FLS-Desaster landete)
- classAccesses: Service, Handler, Rebuilder (für Button/Reparatur)
- Formula-Feld `Data_Quality_Anzeige__c`: **kein** fieldPermissions-Eintrag
  (Formularfelder sind nicht FLS-setzbar — analog Required-Felder, gemessen 505(a);
  Deploy verifiziert).
- ⚠️ Keine User-objectPermissions-Einträge (Haus, gemessen 2026-11-29: Test-Org
  verwirft sie — SCRUM516_LeadScore_Read-Kommentar).

**`SCRUM529_AccountDataQuality_Config`** (Sales Ops):
- objectPermissions `Data_Quality_Config__c`: allowRead/Create/Edit=true, **allowDelete=false** (Haus 516)
- fieldPermissions: alle 5 Gewicht-Felder editable=true, readable=true
- tabSettings `Data_Quality_Config__c` Visible
- classAccesses: Rebuilder, Service

**Zuweisung (Deploy ≠ Assign — 6× fehlgeschlagen, Haus-Regel):**
Read-PS an CLI-User + menschlichen Test-Account in Test-Org (Developer,
Read-back aus `PermissionSetAssignment` in den Handoff-Kommentar); Prod-Zuweisung
an die echten Nutzer = Org-Schritt DevOps beim Release.

### 8. Backfill (AC: alle bestehenden Accounts einmalig)

- Test-Org: Developer führt `AccountDataQualityRebuilder` nach Deploy aus
  (Anonymous Apex), Read-back als Handoff-Nachweis:
  `SELECT COUNT(Id) FROM Account WHERE Data_Quality_Score__c = null` → 0.
- Prod-Org: DevOps beim Release, gleicher Read-back im Release-Kommentar.

## Architektur-Entscheidungen (ADR)

1. **Apex, kein Flow** (Haus-Default). Config-getriebene Gewichtung + 3 Trigger
   (Account, Contact, Config) + Batch-Rebuild + FLS-resilienter Fehlerpfad sind
   Apex-Natur; Flows haben hier wiederholt Deploy-/Schema-Probleme verursacht.
2. **Haus-Pattern SCRUM-516 LeadScore 1:1 reused** (Survey `6fccbc6`):
   Trigger+Handler+Service+loadOnce-Cache+Rebuilder+Read/Config-PS-Paar+
   Config-Trigger→async-Rebuild. Gleiche Form (Score 0–100, änderbare Gewichtung,
   Backfill), live bewiesen — kein Design from scratch.
3. **Config = Custom-Object, nicht Custom Setting/Metadata.** Negative AC
   („Nutzer ohne Sales-Ops-Recht kann Gewichtung nicht ändern") braucht einen
   echten Diskriminator: nur ein Custom-Object hat Object-CRUD+FLS per PS und
   einen auslösbarer Edit-Trigger (Auto-Rebuild). Custom Settings/Metadata: kein
   Trigger, keine brauchbare PS-Steuerung. Präzedenz 487/516. Test-Org hat keine
   rollenspezifischen Profile → Diskriminator = Besitz der Config-PS (wie 516).
4. **Score normalisiert**: `round(100 * Σ(vorhandene Gewichte) / Σ(alle Gewichte))`.
   Default 20 je Element ⇒ alle vorhanden = 100 (AC1); der Bereich 0–100 bleibt
   auch nach Gewichts-Änderungen erhalten (Pflicht aus der Story: „Score von 0
   bis 100"). Schwelle 50 fest im Code (AC „vorerst fest").
5. **Schreibpfad**: Trigger-DML schreibt die Score-Felder; Read-PS hält
   editable=false (Haus 516 ist live der Beweis, dass das im Trigger-Kontext
   funktioniert). Config-**Read** läuft unter FLS des Acting Users (gemessen
   449/487/505) → R1-Read-Grant für alle + `loadFailed`-Resilienz: ein
   Score-Fehler darf kein Speichern sterben lassen. Developer baut die
   runAs-Probe (Restricted User mit nur Read-PS: Kontakt speichern → Save OK,
   Score geschrieben) als Test T-R1 — wie in 516 T2/T4.
6. **Sharing**: kein OWD-Change an Account/Contact. Config-Object OWD ReadWrite
   (Haus). Negative AC über PS-Besitz, nicht über Sharing.
7. **Governor-Limits**: kein SOQL in Loops (ein Aggregate pro 200er-Chunk),
   per-Transaktions-Config-Cache (loadOnce), Rebuilder 200er-Chunks,
   DML nur bei echter Wertänderung, Config-Trigger enqueuet genau einen Batch.

## Technische Akzeptanzkriterien (ergänzend zu den Gherkin-ACs)

- `AccountDataQualityServiceTest`: alle 5 vorhanden → 100; 2/5 → <50;
  Gewichtung geändert → neuer Score (AC8); Bulk 200 Accounts + 400 Contacts mit
  SOQL-Anzahl-Assertion (`Limits.getQueryRows`/`SoqlQuery`-Hausform);
  loadFailed-Pfad (Save wirft nicht, kein Score geschrieben).
- Trigger-Tests: Account-Feldwechsel ändert Score; Kontakt-Insert /
  E-Mail-Entfernung / Kontakt-Delete ändert Account-Score; AccountId-Wechsel
  eines Kontakts aktualisiert old **und** new Account.
- FLS-Test-Paar (Haus SCRUM382-Form): Read-PS-Nutzer sieht Scores (readable),
  kann sie nicht ändern (isUpdateable=false); **negativer Zugriffstest**:
  Nutzer ohne Config-PS → Config-Felder nicht editierbar (AC5), unter runAs.
- E2E Playwright (Frontdoor-Auth, Haus-Regel): Rep öffnet Account → sieht
  Score + Lücken-Liste; Kennzeichnung unter 50 sichtbar.
- `scripts/fls-gate.py`-konform: alle neuen Account-Felder benennen die Read-PS.

## ⚠️ Befunde (Repo-Analyse)

- **Repo trackt nur Classic-Layouts.** Lightning Record Page (App Builder) ist
  Org-Schritt → DevOps beim Release; Tester verifiziert beide UIs.
- **Report-Level-Sharing** („wer darf den Report öffnen") ist nicht in der
  Quelle → Org-Schritt DevOps (Report → Settings).
- **Sprint-Feld** ist über mein Jira-Tool nicht lesbar/setzbar (Feld kommt in
  der API-Antwort nicht zurück) → PO setzt die Sprint-Zuordnung oder nennt mir
  die Sprint-ID.

## Offene Punkte (blockieren die Implementierung NICHT)

- [ ] Konfigurierbare Schwelle (<50) → nur bei Bedarf neues Ticket (PO/User).
- [ ] Report-Spalten-API-Namen → Developer verifiziert via Analytics-API (Command oben).
- [ ] Sprint-Zuordnung → PO.

## Handoff

Autoritative Build-Spec: diese Datei (Branch `feature/SCRUM-529-account-data-quality`).
Story geht an @developer-agent, Spalte „In Bearbeitung".
