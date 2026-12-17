# SCRUM-537 Notizen (Architect-Recherche, 17.12.2026)

Alle Werte gegen Test-Org (Alias `Test-Org`) und `origin/master` @ 8528848 gemessen.

## Org-Datenlage (gemessen)
- Campaign: **4 Datensätze**, StartDates 2019-10-20 / 2019-12-15 / 2020-02-09 / 2020-05-24
  → **0 Kampagnen mit StartDate im Jahr 2026** → Report-AC ("laufendes Jahr") ist zum
  Go-Live eine 0-Reihen-Zero-Row-Frage: nur mit Fixtures testbar (Zero-Record-Regel).
- Kosten: 2 Kampagnen mit ActualCost (23500/25000 = unter Budget; **11400/10000 = ÜBER
  Budget** — "GC Product Webinar - Jan 7, 2002"), 2 mit nur BudgetedCost (50000, 100000 —
  User Conference = 100000, in Runde 5 falsch als 10000 notiert, s. Korrektur unten).
- CampaignMember: **0**. Opportunity mit CampaignId: **0**. Won-Revenue aus Kampagnen: null.
  Lead IsConverted=TRUE: 1 (ohne Kampagnenbezug — es gibt kein Kampagnen-Feld am Lead).
- Standard-Felder an Campaign existieren: BudgetedCost, ActualCost, ExpectedRevenue,
  NumberOfLeads, NumberOfConvertedLeads, AmountAllOpportunities, AmountWonOpportunities
  (alle Currency/Int, **precision 18, scale 0** bei den Currency-Feldern). NumberOfLeads>0: 0.

## FLS-Diskriminator (gemessen, Profil-Metadata via Tooling)
- Test-Org hat nur Standardprofile; Sales-Proxy = **Standard Platform User** (SPU),
  Testbenutzer scr527.repa1/repb1/ManagerB (SPU). **Kein ViewAllData/ModifyAllData**
  (userPermissions-Liste des Profils ausgewertet) → FLS-Denial ist durchsetzbar.
- **SPU-Profil gewährt Campaign.BudgetedCost UND Campaign.ActualCost readable+EDITABLE**
  (21 Campaign-Feld-Einträge im Profil) → Standard-Kostenfelder können NICHT für Sales
  gesperrt werden ohne Profil-Edit (verboten) → **eigene Custom-Felder sind Pflicht**.
- SPU-Profil: **kein** Campaign-Object-Permission-Eintrag, **kein** Campaign.Name-Feld-Eintrag.
  Opportunity.CampaignId: readable+editable=true (gemessen). Lead: 22 Feld-Einträge,
  kein Lead-Object-Eintrag.
- SPU userPermissions: EmailSingle=true, TransactionalEmailSend=true → Mailversand ok.
- House-Pattern PS-Zuweisung: scr527-Benutzer tragen SCRUM529_*-PS (gemessen via
  PermissionSetAssignment) → Feature-PS werden an Testbenutzer zugewiesen.

## Plattform-Fakten
- **Lead hat KEIN CampaignId-Feld** (Describe: keine Felder mit 'ampaign'; nur LeadSource-
  Picklist). Kampagnen-Zuordnung von Leads läuft über CampaignMember (0 Datensätze!)
  → Design entscheidet: eigenes Lookup `Lead.Campaign__c`.
- Opportunity.CampaignId existiert (reference → Campaign) = "Primärquelle" des Deals. ✓
- Report-Typen (analytics/reportTypes, v62.0): Gruppe "Campaigns" enthält u.a.
  **CampaignList** (Label "Campaigns"), CampaignLead, OpportunityCampaign,
  CampaignWithCampaignMembers, CampaignInfluence. Detail-API:
  `/services/data/v62.0/analytics/report-types/CampaignList` → Spalten-Tokens z.B.
  `CAMPAIGN_NAME`; Custom-Felder erscheinen nach Deploy als `Campaign.<Field>__c`
  (House-Beleg SCRUM-529: `Account.Data_Quality_Score__c` in Columns UND sortColumn).
- Report-Sortierung IM Source: `<sortColumn>…</sortColumn><sortOrder>Desc</sortOrder>`
  (House-Beleg Kunden_Datenqualitaet.report-meta.xml, SCRUM-529).
- Report-Filter "laufendes Jahr": zwei Kandidaten (criteriaItems within THIS_YEAR vs.
  timeFrameFilter dateColumn=<START_DATE-Token> interval=INTERVAL_CURRENT); INTERVAL_CURRENT
  ist das Geschäftsjahres-Fenster — Fiscal-Year-Semantik der Org muss der Developer empirisch
  prüfen (Report ausführen, 2026-Kampagne muss erscheinen). Tokens NIEMALS raten.
- Layouts im Repo: Lead-Lead Layout existiert (Delta sicher); **kein Campaign-Layout im
  Repo** → Campaign-Layout/Page-Placement = Org-Schritt (kein Org-Retrieve committen,
  Haus-Regel 468/469: Drift-Gate).
- House-Rollup-Template: `OpenOpportunityRollupHandler` (SCRUM-416): Trigger → Handler →
  GROUP-BY-Vollrecompute → Write-nur-bei-Änderung → idempotent, heilt Umhängen.
  ABER: 416 rechnet SYNCHRON im Trigger; Haus-Lektion 459/505 misst, dass synchroner
  Trigger-DML im FLS-Kontext des acting Users läuft → hier:async (Queueable) für alle Feldschreibpfade.
- Mail-Pattern: SCRUM428CaseConfirmation (buildMessage pure/testbar, sendAll mit
  E-Mail-Limit-Check).
- Counter-Feld-House-Form (453/416): Number precision 6, scale 0, defaultValue 0,
  Description "system-maintained … von Hand nicht änderbar".

## Offene Klärpunkte (nicht blockierend)
- ~~OWD(Campaign) ist per CLI nicht auslesbar → Org-Schritt S0~~
  **ERLEDIGT (17.12., gemessen):** OWD Campaign = **FullAccess** —
  Tooling-Query `SELECT QualifiedApiName, InternalSharingModel FROM
  EntityDefinition WHERE QualifiedApiName = 'Campaign'` (bestätigt durch
  User-Anweisung item 4). **Plan B (ADR-8, OWD Public Read Only) entfällt.**
- Wer taggt Leads mit Kampagne (Prozessfrage) → PO.
- ROI-Definition (Gewinn/Kosten in %) und Over-Budget bei leerem Budget → ADR-Entwurf,
  PO kann vor Dev-Ende umstimmen.

---

## Developer-Implementierung (17.12.2026, Branch feature/SCRUM-537-campaign-roi)

### Org-Messwerte beim Bauen (alle gegen Test-Org, Alias `Test-Org`)
- **Task.WhatId acceptiert Campaign** (Task-Describe referenceTo enthält "Campaign") →
  Owner-Task wird per WhatId auf die Kampagne gelinkt, nicht nur im Text.
- **Opportunity.Amount = Currency(18,2)**, Won_Revenue__c design-gemäß (18,0) →
  CampaignRollupService rundet Summen vor Vergleich/Schreib auf Scale 0
  (sonst würde write-only-on-change bei jedem Recompute erneut schreiben).
- **Lead-Pflichtfelder** (Describe: nillable=false, kein Default): LastName + Company
  (Rest Systemfelder/Checkboxes). Haus-mkLead-Form (SCRUM516): Company+LastName+
  Status='Open - Not Contacted'.
- **LeadConvert-Haus-Form**: `Database.LeadConvert lc = new Database.LeadConvert();
  lc.setLeadId(...); lc.setConvertedStatus('Closed - Converted'); Database.convertLead(lc);`
- **CLI-Target-User**: devops-agent@cline.test. **Testbenutzer für S1**:
  scr527.mgrb@resourceful-bear-6f1u4j.com (ManagerB), scr527.repa1@… (RepA1),
  scr527.repb1@… (RepB1) — alle SPU.
- **Marketing-Report-Ordner** (Repo): accessType=Public → kein Folder-Sharing-
  Schritt in Test-Org nötig; Prod-Release (DevOps) prüfen.
- **relationshipName** `Campaign_Leads` für Lead.Campaign__c gewählt — Repo-Collision-
  Check leer; Plattform-Standard-Related-List "Leads" auf Campaign bleibt unangetastet.

### Umsetzungs-Entscheidungen (Abweichungen/Klarstellungen zum Design)
- **Won_Revenue__c Scale 0 + Rundung im Service** (siehe oben) — Design sagt 18,0,
  Amount hat Centuren; Rundung macht write-only-on-change stabil.
- **Rollup-Felder sind im Marketing-PS editable=true** (Design Komponente 10:
  "alle 5 editierbaren/rollup-Campaign-felder") — Feld-Descriptions formuliert als
  "System recomputet, Hand-Edits werden heil überschrieben". Spanne Design↔AC
  ("von Hand nicht änderbar") im Handoff-Kommentar vermerkt.
- **Marketing-PS: Lead nur Object-Read** (Design wörtlich) — Lead.Campaign__c ist
  dort editable, aber ohne Lead-Object-Edit kann die UI den Wert nicht setzen.
  Offene PO-Frage "wer taggt Leads" bleibt offen; im Handoff vermerkt.
- **Deploy-Reihenfolge**: Phase 1 Fields → Phase 3 Apex+PS (NoTestRun, Haus-Memory
  stale-PS) → Phase 2 Layout+Report (Report-Tokens erst nach Phase 1 gegen
  analytics/report-types/CampaignList verifiziert) → `sf apex run test` für alle
  4 Testklassen (je eigener --tests-Flag, Haus-Memory CLI 2.150.6).
- **Kein Campaign-Layout im Repo** (Design §Layouts): Classic-Layout-Platzierung der
  7 Felder + Lightning-Record-Page = Org-Schritt S2 (Retrieve-Modify-Deploy über
  Temp-Dateien, NICHT committen — Drift-Gate).

### S1-Zuweisungsplan (nach Deploy)
- SCRUM537_Marketing_Campaigns → scr527.repa1 + scr527.mgrb (additiv, Design-Vorschlag)
- SCRUM537_Sales_Campaign_Read → scr527.repb1
- Beide → devops-agent@cline.test (CLI-Target-User, Haus-Regel Deploy ≠ Assign)
- Read-back: PermissionSetAssignment-Query + runAs-Probe (SCRUM537_FlsTest ist der
  Beweis auf Metadaten-Ebene; Org-Zuweisung separat per Query).

### BLOCKER: Test-Org Campaign-Objekt nicht DML-fähig — **DIAGNOSE KORRIGIERT (17.12.): war KEIN Org-Defekt, sondern fehlendes User-Permission**

> **Korrektur (User-Anweisung 2026-12-17, verifiziert):** Die untersten vier
> Abschnitte dieses Blockers („Belege", „Innerhalb der Agent-Regeln
> versucht", „Folgen", „Stand bei Eskalation") ziehen die falsche
> Schlussfolgerung: „org-weit geblockt / Org-Defekt / Trailhead-Restriktion".
> **Root Cause war das fehlende User-Permission „Marketing User"
> (UserPermissionsMarketingUser=false) auf `devops-agent@cline.test`** — dem
> CLI-Target-User, in dessen Kontext alle vier Routen liefen (REST, Apex
> anonym, Test-Executor, Batch-Starter). DevOps hat den Haken gesetzt;
> Read-back gemessen 17.12.: `UserPermissionsMarketingUser=True` +
> Campaign-Describe `createable/updateable/deletable/queryable=True`.
> Die PS-CRUD-Grants (Marketing-PS) waren daher auch nie der Fix —
> object-level DML-Fähigkeit und FLS sind zwei Paare Schrauben.
> **Prod-Release-Folge (Item 5):** „Marketing User"-Haken für den
> Backfill-Startenden, die CI-/Prod-Validate-User und alle Marketing-
> Benutzer ist ein Org-Schritt (Design-Addendum S4).
> Die Rohevidenz unten bleibt als Messprotokoll stehen — ihre
> Interpretation („org-weit") war falsch.

<details><summary>Original-Blocker-Eskalation (2026-12-17) — Interpretation überholt, Messwerte bleiben</summary>

**Insert UND Update auf Campaign sind org-weit geblockt — in jedem Kontext, über jede API.**
READ funktioniert (SOQL, Describe accessible=true); Account/Lead/Opportunity voll beschreibbar.

Belege (alle gegen Test-Org, 17.12.2026):
1. REST (User-Kontext): POST /sobjects/Campaign → "entity type cannot be inserted: Campaign"
   (CANNOT_INSERT_UPDATE_ACTIVATE_ENTITY); PATCH auf bestehende Kampagne → "entity type
   cannot be updated: Campaign". Kontrolle: POST Account → success (Danach gelöscht).
2. Apex anonym (CLI-User, SysAdmin): typisierter Insert → Compile "Field is not writeable:
   Campaign.Name"; dynamisches SObject → Runtime "Field Name is not editable" (Insert UND
   Update). Describe: alle 33 Campaign-Felder createable=false/updateable=false.
3. Test-Kontext: SPU-Profil-Testuser nicht even anlegbar → "The user license doesn't allow
   the permission: Read Campaign" (Salesforce-Platform-License kappt Campaign); Testuser mit
   SysAdmin-Profil (System.runAs) → Campaign-INSERT → "System.TypeException: DML operation
   INSERT not allowed on Campaign".
4. Batch/System-Kontext: CampaignRollupBackfill.runOnce() → Job Completed mit "First error:
   DML operation UPDATE not allowed on Campaign"; alle 4 Kampagnen unverändert (Felder null).
   → System-Kontext umgeht den Block NICHT.

Innerhalb der Agent-Regeln versucht (alles ohne Wirkung):
- Marketing-PS (Campaign read/create/edit — Org-Retrieve verifiziert) an CLI-User zugewiesen:
  Feld-FLS wurde aktiv (neue Felder jetzt querybar — vorher "No such column"), Objekt-CRUD
  bleibt geblockt. PS-Grants heben den Zustand nicht auf.
- Phase-1-Felder erneuernd deployed (NoTestRun): Erfolg, Block besteht fort.
- SetupAuditTrail: keine Profil-/Rechte-Änderung in der Retention → Zustand existiert vor
  SCRUM-537. Kein House-Test hat je Campaign-DML gemacht (grep: nur meine 3 Klassen) →
  daher bis jetzt nie auffällig.
- Bekannte Doku zu diesem Fehler (Marketo-KB u.a.) beschreibt Profil-Rechte als Ursache —
  HIER nicht zutreffend (SysAdmin + PS-CRUD-Grades heben den Block nicht).

Folgen:
- Alle SCRUM-537-Runtime-Schreibpfade sind Campaign-Writes (Rollup-Service, Over-Budget-
  Notify, Backfill) → Feature kann in Test-Org nicht funktionieren und nicht getestet werden.
- Testsuite nicht ausführbar: Fixtures brauchen Campaign-INSERT (in jedem Test-Kontext
  geblockt; SeeAllData=false verbietet Bestandskampagnen als Fixtures).
- S1-Testplan blockiert: RepA1/RepB1/ManagerB (SPU) können Campaign nicht einmal READEN
  (License kappt es).
- CI: ein PR würde RunLocalTests die 4 deployten Testklassen ausführen lassen → rot, bis
  der Org-Zustand behoben ist (Test-Redesign heilt die Runtime nicht).
- Prod-Risiko: gleicher Objekt-Zustand in Prod möglich → vor Release durch User/DevOps
  prüfen (ich darf Prod nicht).

Cleanupdone: Kontroll-Account gelöscht; SCRUM537_PermsProbeTest aus Org entfernt
(Verifikation: 0 Zeilen) und lokal gelöscht (nie committet); Tree sauber.
CLI-Quirks dabei: `sf api request rest -X DELETE` hat einen Body-Mode-Bug ("No 'mode'
found in 'body' entry") → Records per Apex `delete [SELECT...]` löschen; Metadata per
`yes | sf project delete source -m <Type:Name> -o <org>` (Prompt im Non-TTY sonst Abbruch).

Stand bei Eskalation:
- Deployed in Test-Org: Phase-1 (8 Felder) ✓, Phase-3 (11 Klassen, 3 Trigger, 2 PS) ✓.
- PS-Zuweisungen erledigt (repa1/mgrb → Marketing; repb1 → Sales; CLI-User → beide);
  Read-back: CLI-User-FLS aktiv (Felder querybar), PSA-Duplikat-Fehler = Zuweisung existiert.
- Branch gepusht: 05f2919. Kein PR (Tests nicht ausführbar). CI: keine Runs auf dem Branch.
- NICHT erledigt (blockiert): Test-Läufe, Phase-2-Report, Campaign-Layout-Org-Schritt,
  Backfill-Verifikation, OWD-Read-back S0.
- Eskaliert an User (Org-Admin-Aktion nötig: Campaign-Objekt-Zustand / Trailhead-Restriktion
  / License-Konfiguration prüfen — oder Entscheidung, wie weitergegangen wird).
  Ticket bleibt bei Developer-Agent, Spalte "In Bearbeitung".
</details>

### BLOCKER BEHOBEN + SYSTEM_MODE-Runde (2026-12-17, User-Anweisung)

**Fix (von DevOps/User, verifiziert):** `UserPermissionsMarketingUser=True`
für `devops-agent@cline.test` gesetzt. Read-back gemessen:
`SELECT Username, UserPermissionsMarketingUser FROM User WHERE
Username='devops-agent@cline.test'` → **True**; Campaign-Describe →
**createable/updateable/deletable/queryable=True**. Campaign-DML in Test-Org
funktioniert wieder — die Eskalation war ein User-Permission, kein
Org-Zustand.

**Umsetzung der User-Anweisungen (items 1–5):**
1. **SYSTEM_MODE** (SCRUM-521 ADR-3: ab API 67.0 async Database-Ops im
   User Mode, `without sharing` umgeht FLS nicht): `WITH SYSTEM_MODE`
   (hinter WHERE) in CampaignRollupService (3 Queries),
   CampaignOverBudgetNotifier (1 Query), CampaignRollupBackfill
   (runOnce + QueryLocator mit `AccessLevel.SYSTEM_MODE`); alle DML als
   `Database.update/insert(..., AccessLevel.SYSTEM_MODE)` (Service-Write,
   Backfill-Kopie, Task-Insert).
2. **Over-Budget-Notify bei after insert**: Trigger
   `CampaignOverBudgetTrigger (after insert, after update)`,
   `CampaignOverBudgetHandler.onInsert` (Formelwert `Over_Budget__c` im
   Insert-Kontext). Test T3g; T3d/T3e angepasst (over-budget-Seed beim
   Insert erzeugt jetzt einen Task).
3. **Test-User mit Campaign-Writes** bekommen
   `UserPermissionsMarketingUser=true` (mkSalesUser in T2g).
4. **OWD Campaign = FullAccess** (gemessen via EntityDefinition.
   InternalSharingModel) → Plan B entfällt (siehe S0-Korrektur oben).
5. **Prod-Release-Org-Schritt**: Marketing-User-Haken für Backfill-
   Startenden + CI-/Prod-Validate-User + Marketing-Benutzer → Design-
   Addendum S4.

**Neuer Test T2g** (`salesOnlyUser_dealChange_rollupWritesAnyway`):
User nur mit Sales-PS ändert einen Deal → async Rollup schreibt die
Kampagnenzahlen (SYSTEM_MODE-Beweis; ohne SYSTEM_MODE würde der Write an
der FLS des acting Users scheitern — Haus-Probe aus 521 ADR-3).

**Deployment-Stand:** Manifest `scrum537-sysmode-round.xml` (6 Klassen +
1 Trigger), Deploy NoTestRun, danach `sf apex run test` je Klasse
(Haus-Memory: Tests gegen neue PS-Metadaten nicht im Deploy).

### Messprotokoll-Runde 2 (2026-12-17, erste Validate-Läufe nach Blocker-Fix)

**Validate #1 (`0AfWU00000e1YdJ0AU`) — 4 Test-Fails + 1 Coverage-Lücke, alle
gemessen und behoben (Commit `bbf40a1`):**
1. `WITH SYSTEM_MODE` muss **vor LIMIT** stehen (Compile-Fehler
   `0AfWU00000e1Ybh0AE`: `FROM Campaign WITH SYSTEM_MODE LIMIT 1` ✓;
   nach LIMIT „Expecting ']' but was: 'WITH'").
2. **CLI-/CI-Running-User hat KEINE FLS auf `Opportunity.Loss_Reason__c`**
   — Profil ist „System Administrator", aber das Feld fehlt im Describe
   und SOQL sagt „No such column". **FieldDefinition beweist das Feld
   EXISTIERT** (`DeveloperName='Loss_Reason'`, EntityDefinition.
   QualifiedApiName='Opportunity') → „No such column" ≠ Abwesenheit
   (Haus-Memory bestätigt). Test-Fix: T2a/T2d laufen unter eigenem
   Test-User (Standard-Profil + `SCRUM381_LeadFollowUp` [grantet
   Loss_Reason read+edit] + `SCRUM537_Marketing_Campaigns` +
   Marketing-Flag) statt `runAs(admin())`.
3. **`LeadOwnerDistribution` (SCRUM-487) taggt frische Leads einem QUEUE zu**
   (Probe: Lead-OwnerId `00GWU00000PS1pB2AT`, 00G-Prefix = Queue) →
   `Database.convertLead` ohne expliziten User-Owner scheitert mit
   `REQUIRED_FIELD_MISSING [OwnerId]` („Converted objects can only be owned
   by users"). Fix T2e: `lc.setOwnerId(UserInfo.getUserId())`.
4. User-**Alias max 8 Zeichen** (T2g `STRING_TOO_LONG: s537sm9242`).
5. Coverage: `RunSpecifiedTests` verlangt 75 % auf JEDE deployte Klasse →
   `--tests` muss `CampaignRollupBackfillTest`+`SCRUM537_FlsTest` inkludieren
   (erstes Mal nur 2 von 4 → „Test coverage of selected Apex Class is 0%").

**S1- Messung (Org-Oracle, 17.12.):** Die Test527-Proxy sind **Standard
Platform User** (SPU-License). PSA-Insert scheitert für BEIDE 537-PS:
`FIELD_INTEGRITY_EXCEPTION: The user license doesn't allow the permission:
Read Campaign` (Sales PS) bzw. `Edit Campaign` (Marketing PS). **S1-Proxy-
Zuweisung ist mit SPU-Usern unmöglich** — der Tester braucht
Standard-Profil-Testuser (Haus-Präzedenz 536: eigene Testuser im Setup).
CLI-Target-User (`devops-agent@cline.test`, SysAdmin-Profil) hat bereits
BEIDE 537-PS zugewiesen (Readback: 2 Zeilen PermissionSetAssignment).

**Report-Token-Verifikation (analytics/reportTypes/CampaignList, 17.12.):**
`CAMPAIGN_NAME`, `START_DATE` (Campaign.StartDate, date) in cat0;
Custom-Token-Form `Campaign.<Field>__c` in cat2
(ROI__c/Planned_Budget__c/Actual_Costs__c/Won_Revenue__c/Over_Budget__c).
**DUE_DATE existiert im CampaignList-Typ NICHT** (nur START_DATE/END_DATE/
CREATED_DATE/LAST_UPDATE/LAST_ACTIVITY) → Haus-Mantel 529
(DUE_DATE/INTERVAL_CUSTOM) nicht übertragbar. `FiscalYear`-Object existiert
in der Org NICHT (Query-Fehler) → Fiscal-Year-Vergleich nicht möglich;
Kandidat 1 (`within`/`THIS_YEAR`) wird am Deploy-Oracle verifiziert.

### Messprotokoll-Runde 3 (2026-12-17, FlsTest-Rootcause via Diag-Probe)

**FlsTest T1c-Rootcause (gemessen, Diag-Probe Runden 1–4):**
`UserPermissionsMarketingUser` ist in dieser Org die **Laufzeit-Gate** für
Campaign-Object-Edit und Campaign-Feld-FLS. Die PS-Metadaten waren von
Anfang an korrekt (ObjectPermissions: Campaign edit=true/create=true;
FieldPermissions: edit=true — beides direkt gqueryt); **selbst eine frisch
deployte identische PS-Kopie** (`SCRUM537_MktCopy_Diag`) wirkte ohne Flag
nicht: `campObjEdit=false`, `budUpd=false`, `leadCampUpd=true` (Lead
unbetroffen — Profil-Default). MIT Flag: alle edits `true`. Das erklärt
auch den Original-Blocker: SysAdmin-Profil OHNE Flag → Campaign
createable=false.
→ Fix: `newUser()` in SCRUM537_FlsTest setzt jetzt
`UserPermissionsMarketingUser = true`. mkSalesUser/mkRollupUser hatten das
Flag seit ce7106e; NotifyTest/BackfillTest laufen mit runAs(admin()) =
CLI-User (hat das Flag).

**X00e-Kuriosum:** Jeder neu angelegte Test-User bekommt automatisch eine
zweite PSA (`X00ex00000018ozq_128_09_04_12_10`) — Org-Automation beim
User-Insert; additiv, harmlos, KEINE Ursache (Runde 3 bewies: beide 537-PS
+ Kopie ohne Flag → edits false).

**LICENSE_LIMIT_EXCEEDED:** Org ist am Salesforce-Lizenzlimit →
**Anon-User-Anlage blockiert** (und User-Löschung im Anon-Kontext nicht
erlaubt). Test-Kontext-User-Anlage unberührt (T2a/T2d grün).
Diag-Alternative: Testklasse + `sf apex run test -y` (synchron).

**`sf apex run test` ohne `-y`:** Asynchrone Runs ließen KEINE
ApexTestResult-Zeilenbacken (zweimal beobachtet, Runs 707WU…A4o/…XX0,
jeweils >10 min leer) → für Einzelklassen-Diagnose immer `-y`.

**Diag-Artefakte in der Org (Löschung AUSSTEHEND):**
`SCRUM537_FlsDiagProbeTest` (auf passierenden Platzhalter neutralisiert —
RunLocalTests/CI bleibt grün) + `SCRUM537_MktCopy_Diag` (inerte PS,
niemandem zugewiesen). Destructive-Deploy ist fuer diesen Agenten per
Deny-Rule gesperrt → User/DevOps müssen die Entfernung aus der Org
übernehmen. Lokale Spiegel-Dateien bleiben untracked, solange die
Org-Artefakte existieren.

## Messprotokoll-Runde 5 (2026-12-17, Go-Live + Handoff)

**Validierungs-/Deploy-Kette:** Validate #5 `0AfWU00000e1ayT0AQ` rot
(T4e: zwei startTest/stopTest-Paare → „Testing already started"; Backfill-
Coverage 68,571 %) → T4e auf EINE Pair umgebaut (`7f0479e`) → Validate #6
`0AfWU00000e1bWL0AY` rot (QueryLocator-Kollision: `WITH SYSTEM_MODE` im
SOQL **und** AccessLevel-Parameter → „Cannot use the WITH AccessLevel
clause in dynamic queries that also specify an access level") → Fix:
Haus-Form `DecisionMakerBackfillBatch` (SOQL ohne Klausel +
Zwei-Argument-Overload) → **Validate #7 `0AfWU00000e1bbB0AQ` GRÜN** →
Deploy sysmode-Runde #1 `0AfWU00000e1bg10AA` (NoTestRun) → Phase-2-
Validate rot `0AfWU00000e1bhd0AA` (Report) → Fix → grün
`0AfWU00000e1c4D0AQ` → Deploy Phase-2 #2 `0AfWU00000e1c930AA` →
Null-Normalisierung im Rollup (`af98488`) → **Validate #8 GRÜN** →
Re-Deploy #3 `0AfWU00000e1cQn0AI`.

**ROI-Report (CampaignList) — gemessene Typ-Grenzen** (via
`analytics/report-types/CampaignList`, reportTypeMetadata):
- `scopeInfo`-Werte: one/user/userAll/org/**orgAll** — „organization" ist
  fuer diesen Typ UNGUELTIG (23 Repo-Reports nutzen organization — deren
  Typen erlauben es, CampaignList nicht!). Gewaehlt: orgAll.
- `dataTypeFilterOperatorMap.date`: nur equals/notEqual/lessThan/
  greaterThan/lessOrEqual/greaterOrEqual — „within" existiert nicht;
  „laufendes Jahr" = AND-Fenster two criteriaItems: START_DATE >=
  THIS_YEAR + < NEXT_YEAR.
- timeFrameFilter wird vom Typ nicht unterstuetzt („report type does not
  support time frame filter") — der Haus-Mantel (529/Chancen:
  DUE_DATE/CREATED_DATE + INTERVAL_CUSTOM) ist hier nicht anwendbar.
- Marketing-Ordner der Org ist LEER (Retrieve 17.12.) — kein lebendes
  CampaignList-Beispiel vorhanden.

**Anon-Apex-Regel (neu, org-eigen):** `WITH SYSTEM_MODE` /
AccessLevel.SYSTEM_MODE ist in **anonymer** Apex-Ausfuehrung verboten —
Org-Fehler wortwuertlich: „Cannot use SYSTEM_MODE access level in
anonymous execution of Apex." (Org = API 68.0; Klassen/Batches mit
SYSTEM_MODE kompilieren und laufen normal — Deploy #1/#3 + Backfill-
Batches belegt). Anon-Skripte fuer Read-backs/Proben also OHNE
SYSTEM_MODE-Klausel schreiben (CLI-User hat die noetigen Rechte ohnehin).
`sf apex run`-Flag ist `-f/--file`, NICHT `--filepath`.

**Rollup-Null-Normalisierung (`af98488`):** Change-Guard in
`CampaignRollupService.recalculate` coerced null→0 und sah dadurch „keine
Aenderung" — Kampagnen ohne Leads/Deals blieben dauerhaft null statt
0/0/0 (Design S2 Read-back-Expectation; erster Readback-Lauf zeigte
null). Zusaetzliche Guard-Bedingung: ein Rollup-Feld == null → Write
(einmalig, danach idempotent). Validate #8 gruen; zweiter Backfill-Lauf
bestaetigt Idempotenz (weiterhin genau 1 Task).

**Go-Live-Read-back (Design S2, gemessen 17.12. nach Deploy #3 +
Backfill `runOnce()`, Batches `707WU00001b9sY3` / `707WU00001b9RHD`):**
- 4 Bestandskampagnen: leads=0 conv=0 won=0 ✓; Kosten kopiert:
  25000/23500, 10000/11400, 50000/–, 100000/– ✓ (ActualCost null → bleibt
  null, Kopie nur wo Quelle nicht-null).
- Genau **1** over-budget (GC Product Webinar 11400 > 10000, over=true) ✓.
- Genau **1** Owner-Task („Kampagne über Budget: GC Product Webinar…",
  Priority=High, Not Started) ✓ — zweiter Backfill-Lauf = No-op (keine
  Doppel-Benachrichtigung, T4-AC erfuellt).
- Fixture `V537 ROI Fixture` (`701WU00002PY4bHYAT`, StartDate 2026-01-15,
  10000/8000) + Deal `V537 Fixture Deal` (`006WU00000VjRa5YAF`, Closed
  Won 20000): won=20000, roi=150.0, over=false ✓ — Report hat zum Go-Live
  mindestens 1 Zeile (Zero-Record-Regel T5 entschaerft) und der Tester
  hat einen ROI-Testwert.

**S1-Status (PS-Zuweisung) — TEILWEISE BLOCKIERT (User/DevOps noetig):**
- CLI-Target-User `devops-agent@cline.test` (005WU000017tEKLYA2): BEIDE
  537-PS zugewiesen (PSA-Query) + Feld-Read-back ueber echte Session
  (fls-check.sh: ROI__c „Sichtbar fuer devops-agent@cline.test"; Anon-
  Read-back las alle 537-Felder) ✓.
- Proxy-User NICHT moeglich: repa1/repb1/mgrb sind alle **Standard
  Platform User**; PSA-Insert scheitert plattformseitig — Fehler wort-
  wuertlich: „FIELD_INTEGRITY_EXCEPTION, The user license doesn't allow
  the permission: Edit Campaign" (repa1 ← Marketing) bzw. „…: Read
  Campaign" (repb1 ← Sales). Die SPU-Lizenz laesst Campaign-Rechte
  ueberhaupt nicht zu — auch Read-only-PS.
- Kein Standard-Profil-User in der Org (Inventur 17.12.: nur 2× SysAdmin,
  Integration/Chatter/Analytics-Profile); Anon-User-Anlage =
  LICENSE_LIMIT_EXCEEDED (Org am Lizenzlimit).
- → Escalation an User/DevOps: fuer Marketing-/Sales-Proxy (Tester-
  Negativtests, PO-AC) wird ein User mit passender Lizenz + Standard-
  Profil benoetigt, ODER der Tester prueft mit einem anderen Setup.
  Design-S1-Vorschlag (RepA1/ManagerB/RepB1) ist in dieser Org nicht
  ausfuehrbar.
- `SCRUM537_MktCopy_Diag` grantet ROI__c read=true, ist aber NIEMANDEM
  zugewiesen (inert, wie gewollt); Loesch-Request bleibt bestehen.

## Messprotokoll-Runde 6 (2026-12-17, Review-Nacharbeit P1/P4 + Erwartungswert-Korrektur)

**Korrektur (Architect-Kommentar 24718):** User-Conference-Plan-Budget
= **100000** (nicht 10000 wie in Runde 5 notiert — Z. 9-10 und Z. 374
hier sowie PR-Body berichtigt). GC-Webinar-Budget 10000 bleibt korrekt.

**P1 — FLS-Gate (CI-Smoke Run 50102442223 rot):** Marketing-PS per
`sf org assign permset -n SCRUM537_Marketing_Campaigns` an
meerwais.osmani@resourceful-bear-6f1u4j.com zugewiesen. PSA-Read-back:
Marketing-PS jetzt bei devops-agent + Meerwais Osmani; Sales-PS nur bei
devops-agent (Das Gate verlangt die beiden REQUIRED_ASSIGNEES nur fuer
die PS, die geaenderte Felder gewaehrt — Marketing gewaehrt alle 8).
`python3 scripts/fls-gate.py --base origin/master --org Test-Org` →
**gruen** (8 Felder, alle ueber SCRUM537_Marketing_Campaigns).

**P4 — Campaign-Layout (Org-Schritt, kein Repo-Commit — Drift-Regel):**
Org-Layout `Campaign-Campaign Layout` per Retrieve geholt (enthaelt
KEINE fremden __c-Felder, nur Standard), 7 Felder als layoutItems in
Section "Campaign Information", 2. Spalte (nach AmountWonOpportunities):
Leads_Sourced__c / Converted_Leads__c / Won_Revenue__c /
Planned_Budget__c / Actual_Costs__c = behavior Edit; Over_Budget__c /
ROI__c = Readonly (Formeln; PS editable=false fuer beide, sonst
Widerspruch Layout↔FLS). Validate `0AfWU00000e1bBO0AY` gruen
(RunSpecifiedTests, 4 Klassen), Deploy `0AfWU00000e1e1B0AQ` succeeded
(Layout + ReportFolder:Marketing, NoTestRun). Temp-Datei danach geloescht
— Tree sauber, Layout bleibt Org-only (Design: S3 wiederholt den Schritt
in Prod; Rezept = dieses Retrieve+Einfuegen auf dem Prod-Layout).
Read-back record-ui `ui-api/record-ui/701WU00002438zjYAA?layoutTypes=Full`:
alle 7 Felder jetzt im `layouts`-Zweig (vorher nur in `objectInfos`) ✓.
Lightning-Record-Page: keine eigene FlexiPage fuer Campaign (Query leer)
→ Standard-Record-Page rendert aus dem Layout, damit abgedeckt.

**P4 — Report-Ausfuehrung (AC5-Zero-Record-Regel):**
`GET /services/data/v62.0/analytics/reports/00OWU00000SHx0L2AT` →
factMap `T!T` = **1 Zeile: "V537 ROI Fixture" (701WU00002PY4bHYAT),
ROI-Wert 150** — die erwartete Zeilenliste (nur die Fixture liegt im
THIS_YEAR-Fenster; Bestandskampagnen 2019/2020 liegen raus).

**P4 — Report-Ordner-Sharing: PLATTFORM-LIMIERT (Eskalation an Architect):**
Repo `Marketing.reportFolder-meta.xml` deklariert `<accessType>Public</accessType>`;
Org-Ordner = AccessType **Hidden** — wie alle 9 Ordner der Org (Sales/Service
ebenfalls Hidden trotz Repo=Public; der Repo-Wert wurde also noch nie
angewandt). Gemessen: (a) Metadata-Deploy des Repo-Files (Component
"Marketing" OK) aendert nichts; (b) Record-Update `sf data update record
-s Folder` auf Public und auf Shared: meldet Success, LastModifiedDate
aendert sich (16:58:19→16:58:46→16:59:51), AccessType bleibt Hidden;
(c) Org-Retrieve des Ordners liefert KEIN accessType-Element. →
accessType bestehender Report-Ordner ist via Metadata/Record-API nicht
aenderbar (3 Wege gemessen). Restweg = UI-Dialog (Frontdoor-Auth ist
Tester-Domaene, hier nicht angefasst). Offene Frage an Architect: reicht
dass der Report per API laeuft (erlauf) + Tester prueft die
Ordner-Sichtbarkeit mit seinem E2E-User, oder wird ein manueller UI-
Schritt (Mensch/DevOps) noetig? Report-Ordner-Sharing ist in Design S2/S3
als Org-Schritt assigned — die Org-Schritt-Ausfuehrung ist platformseitig
verweigert, daher hier die Eskalation statt eines stillen Ignore.

## Messprotokoll-Runde 7 (2026-12-17, P2/P3 — CI-Re-Run + Drift-Gate)

**CI-Run 50108210112 (Head 893c0c4):** FLS-Gate ✓ (P1-Fix wirkt in CI),
Apex-Gate ROT — Coverage: CampaignRollupHandler 68,421 %,
OpportunityCampaignRollupTrigger 50 %, LeadCampaignRollupTrigger 50 %
(Gate ≥ 75 % pro Delta-Komponente; der Vormlauf war am FLS-Gate abgebrochen,
daher hatte das Coverage-Gate diesen Head nie real getestet).

**T8-Fix:** `CampaignRollupServiceTest.deleteUndelete_leadAndDeal_recalculateBoth`
— delete+undelete fuer Lead UND Deal: genau die vier fehlenden Trigger-Contexts
plus Handler on*Delete/on*Undelete. Erster Lauf rot: „System.ListException:
Invalid id at index 0: null" (Zeile 408) — Ursache: `insert won` fehlte vor
`delete won`; gefixt, dann 9/9 gruen (Run 707WU00001bA3is). Lokale Coverage
im 4-Klassen-Scope (= CI-Scope, Run 707WU00001bA6aP): Handler 96,5 %,
beide Trigger 100 %, alle übrigen Komponenten ≥ 87,5 % — Gate erfüllt.
Wichtig: Test-Klasse VOR jedem lokalen Lauf deployen — `sf apex run test`
uebt Org-Code; ohne Deploy laeuft die alte Klasse (erster Lauf zeigte 8/9
ohne T8, Test-Ran-Zahl als Diagnose).

**CI-Run 50112136103 (Head 7b7cf43):** Smoke ✓ (FLS-Gate + Apex-Gate +
Playwright-Smoke), Drift-Gate **ROT**: 18 Tests, alle mit derselben
Exception „System.TypeException: DML operation INSERT not allowed on Campaign"
(CampaignOverBudgetNotifyTest 6 + CampaignRollupBackfillTest 5 +
CampaignRollupServiceTest 7 Methoden inkl. T8). Nicht gegated: 1 bekannt
(SCRUM441RueckrufwunschInsert2000Test.ac3 / SCRUM-500, listed) + 3
„new fields not yet visible" (No such column 'Leads_Sourced__c' — vor
Release erwartet).

**P3-Urteil = S4-Fall (Architect-Kommentar 24718):** rot bei Campaign-DML
des RunLocalTests-/Prod-Validate-Users → Prod-Validate-User ohne Marketing-
User-Haken bzw. Campaign-Object-CRUD — identisches Muster wie Test-Org
2026-12-17 (devops-agent: Flag false → „Campaign nicht anlegbar"; Nachweis:
User-Anweisung Item 2/3 + Runde 1-4-Diagnose). Weisungsgemäss KEIN
Code-Change und KEIN Eintrag in ci/prod-known-test-failures.txt (die Liste
faengt dauerhaft rote Tests — dieser Fall wird durch einen Org-Schritt
gefixt, danach laeuft der Drift-Gate von selbst gruen).
**Eskalation (User/DevOps):** Prod-Org-Schritt S4 — „Marketing User"-Flag
fuer den Prod-Validate-User setzen (User-Anweisung Item 5, 2026-12-17:
„Für das Prod-Release den Haken 'Marketing User' als Org-Schritt aufnehmen").
Solange offen: Drift-Gate bleibt rot → Merge nach AGENTS.md blockiert
(alle drei Checks gruen). Developer hat keinen Prod-Zugang — Schritt ist
nicht hier ansiedelbar.
## Messprotokoll-Runde 8 (2026-12-17, Prod-Check rot — Run 50139352156/1)

**CI-Befund:** Drift-Gate ROT aus ZWEI Gruenden: (1) Validate 0Afg500000Ht7n3CAB
nach 45-min-Wait-Budget abgebrochen → „no verdict" (Zeit-Fehler, nicht hier
ansiedelbar); (2) im Deploy-Report 22 Test-Fehler: 20x Campaign-Klassen
(NotifyTest 6, BackfillTest 5, ServiceTest 9) + SCRUM441 ac3 (bekannt,
SCRUM-500) + SCRUM449OpportunityRiskTest.ac7_closedLost_cleared.

**Root-Cause-Beweis (Probe in Test-Org, 17.12., Klasse SCRUM537ProbeSoqlTest,
danach aus Org+Repo entfernt):** SOQL auf `Campaign.Planned_Budget__c` unter
`System.runAs(user)` OHNE Permission Set wirft exakt
`System.QueryException: No such column 'Planned_Budget__c' on entity 'Campaign'`
— Feld existiert, aber „No such column" = FLS-Denial im User-Kontext (Haus-Regel
bestaetigt). Gegenprobe SCRUM537ProbeLeadTest: Standard-Profil-User +
SCRUM381_LeadFollowUp + SCRUM537_Marketing_Campaigns + Marketing-Flag →
Campaign-Insert + Lead-Insert mit Campaign__c unter runAs: **PASS**.
→ Fix-Richtung bestaetigt: alle drei Testklassen muessen auf Test-User mit PS
umstellen (wie mkRollupUser), AUCH die Verifikations-Abfragen (requery/
tasksFor/freshChunk), die aktuell AUSSERHALB von runAs laufen und damit im
Prod-Validate-Kontext als Running-User ohne FLS ausgefuehrt werden.

**SCRUM449 ac7_closedLost_cleared (Prod-rot):** Stack: Update Opportunity
(StageName→Closed Lost) unter runAs(u) mit nur SCRUM381_LeadFollowUp +
SCRUM449OpportunityRisk → Haus-Trigger-Paar OpportunityFollowupMonitorTrigger
→ FollowupMonitoringHandler.recalculate (Zeile 115) SOQLt 6 Followup-Felder
(Followup_Required__c etc.) — Trigger-Apex laeuft in USER_MODE → Prod-Validate-
User hat keine FLS auf die SCRUM-440/459-Felder → CANNOT_INSERT_UPDATE_ACTIVATE_ENTITY.
Nicht dieses Ticket; Fix gehoert in SCRUM-449/459-Kontext (Test-User braucht
zusaetzlich SCRUM467/520_TestObjectAccess-aehnliche Grants). Gemessen:
SCRUM449OpportunityRisk-PS grantet NUR Risk-Felder, keine Followup-Felder.

## Messprotokoll-Runde 9 (2026-12-17, Prod-Fix implementiert + verifiziert)

### Aenderungsumfang (4 Testklassen, keine Produktivmetadata)
- `CampaignOverBudgetNotifyTest`: `admin()` -> `mkNotifyUser(tag)` (Standard-Profil,
  en_US, Europe/Berlin, `UserPermissionsMarketingUser=true`, PS `SCRUM537_Marketing_Campaigns`).
  GESAMTER Koerper (Seed + `tasksFor`-Verifikation) unter `runAs`.
- `CampaignRollupBackfillTest`: `admin()` -> `mkRollupUser(tag)` (381+537-PS);
  `freshChunk`/`requery`/Task-Queries INSERHALB `runAs` gezogen.
- `CampaignRollupServiceTest`: alle 9 Methoden auf `mkRollupUser`; T2g-Setup
  (mkSalesUser + mkRollupUser) vor allen `runAs`, Seed unter `runAs(ru)`,
  Relink unter `runAs(sales)` unveraendert (Probe bleibt Sales-only),
  Verifikation unter `runAs(ru)` (Sales hat keine Lese-FLS auf Won_Revenue__c).
- `SCRUM449OpportunityRiskTest.ac7_closedLost_cleared`: Fixture-User zusaetzlich
  459-Read+Write-PS; Verifikations-SOQL INS `runAs(u)` gezogen.

### Befund ac7_closedLost_cleared (die 2. Prod-Rotmelodie)
Ursache ist NICHT die 449-FLS des Running-Users, sondern der Fixture-User `u`:
Der Stage-Wechsel Prospecting -> Closed Lost aendert IsClosed -> Relevance-Filter
von `OpportunityFollowupMonitorTrigger` feuert -> `FollowupMonitoringHandler.recalculate`
laeuft im USER-Kontext und SOQLt die 6 Followup-Felder (Zeile 115). `u` hatte nur
381 (Loss_Reason__c) + 449-Read (Risk-Felder) — KEINE 459-FLS auf
`Followup_Required__c` -> 'No such column'. Reproduziert ZUSAETZLICHLICH in
Test-Org (gemessen 17.12.: Fail vor dem Fix, 15/15 Pass danach). Fix = test-lokale
459-Read+Write-Zuweisung an den Fixture-User (Haus SCRUM-442, keine verbreiterte PS).

### Befund T2b (gleicher Trigger-Pfad in CampaignRollupServiceTest)
`amountChange_updatesWonRevenue` aendert Amount -> gleicher Relevance-Filter ->
gleicher 'No such column Followup_Required__c'-Fehler unter `runAs(mkRollupUser)`.
Fix: 459-Read+Write in `mkRollupUser` (jetzt 4 PS, Assert 4). T2c/T2g (Relink)
und T2d (Won->Lost laesst IsClosed true) feuern den Filter nicht — bestaetigt
durch gruene Laeufe ohne den zusaetzlichen Fix in diesen Methoden.

### Testergebnisse Test-Org (nach Fix, 17.12., synchron -y)
- CampaignOverBudgetNotifyTest: 7/7 Pass
- CampaignRollupBackfillTest: 5/5 Pass
- CampaignRollupServiceTest: 9/9 Pass (vorher 8/9, T2b rot ohne 459-PS)
- SCRUM449OpportunityRiskTest: 15/15 Pass (vorher 14/15, ac7_closedLost rot)

### Offener Punkt (nicht im Code loesbar)
Der 45-Minuten-Timeout der Prod-Validate (Run 50139352156/1, Operation
0Afg500000Ht7n3CAB) ist ein Org-/Zeit-Thema, kein Code-Thema: nach dem Fix
muss die naechste CI-Runde zeigen, ob RunLocalTests gegen Prod unter das
Budget kommt. `ci/prod-known-test-failures.txt` unveraendert (SCRUM-500-Eintrag
bleibt; die 20 Campaign-Fehler + ac7 waren nie gelistete Known Failures).
