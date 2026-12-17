# SCRUM-536 Notizen (Developer)

## Arbeitsumgebung
- Worktree: `/home/fino/Desktop/SoftwareProjects/Salesforce/wt-SCRUM-536`, Branch `feature/SCRUM-536-fair-lead-distribution`
- Commits: `7e338c3` (Design Architect) → `70b2c89` (Phase 1: Countries__c + 2 Picklist-Werte) → `4fe9584` (Tests+Manifest) → `1d62e0e` (validate r1) → `59673b1` (validate r2) → `ee9f264` (validate r3: Fixture-Grants + Seed-Pattern + fls01-Split) → `e312453` (R-1-Fix: Namens-Form + cm05) → `cca655f` (O-6-Sweep: Prod-Form Fixtures + Guidance)
- Org: **Test-Org** (alias), CLI-User devops-agent@cline.test, Instanz resourceful-bear-6f1u4j-dev-ed
- Input: `docs/SCRUM-536-design.md`, Jira-Kommentare 24690 (ADR) + 24691 (PO bestätigt O-1/O-2/O-5)

## Befunde (verifiziert)
- **F1:** Lead hat **KEIN** `CountryCode`-Feld! Describe Test-Org zeigt nur `Country` (type string). Der Design-Name existiert nicht → implementiert mit `l.Country`. **Abweichung in PR + Jira dokumentieren.**
- **F2:** `Absence__c` ist org-only (nicht im Source), OWD **Private**, kein PS granted Read darauf. → `SCRUM487_Trace_System` bekommt objectPermission allowRead + FLS auf `Absent_User__c`/`Start__c`/`End__c` (editable=false). Ohne das sieht der Config-Load 0 Abwesenheiten (449-Falle: still falsch statt laut kaputt).
- **F3:** `Owner_Distribution__c` hatte 9 Werte in Test-Org; + `Country`, + `Reassigned_Deactivation` = 11 (Commit 70b2c89).
- **F4:** Queue-Metadata: `queues/<Name>.queue-meta.xml` mit `<queueSobject><sobjectType>Lead</sobjectType></queueSobject>`. Bestehende Org-Queues (Billing, First_Level_Support, …) sind Case-only. **VERIFIED: Queue-Deploy成功 (NoTestRun-Deploy 2026-12-16, Created).**
- **F5:** Report: `reportType` = `LeadList`, `scope` = **org** (LeadList verlangt org, nicht organization), groupingsDown `Lead.Owner_Region__c` + `OWNER`, timeFrameFilter `Lead.Owner_Change_On__c` INTERVAL_THISMONTH. Member folder-qualifiziert: `Sales/SCRUM536_Lead_Fairness`. **VERIFIED:** `INTERVAL_THISMONTH` ist ein gültiger UserDateInterval-Token (CLI `@salesforce/types` metadata.d.ts Enum, 2026-12-16 — die SCRUM-442-Falle war `INTERVAL_LAST3MONTHS`, existiert nicht). Columns dürfen kein Gruppierungsfeld wiederholen (Org lehnt gleiches Feld als Column+Grouping ab, SCRUM-477/505) → Columns nur COMPANY + Lead.Owner_Distribution__c. **VERIFIED: Report-Deploy成功 (Created).**
- **F6:** Config-Tabellen in Test-Org **leer** (0 Region-Rows) → Fixtures nötig für AC2/3/4/6; 0 Records = UNTESTED, nicht PASS.
- **F7 (tmpVar1, GELÖST 2026-12-16):** Die Phase-Reorder-Hypothese ("Absence-Insert vor anderer Custom-Object-DML") ist **falschgestellt** (validate `0AfWU00000dzp7B0AQ`: Reorder brachte keine Besserung). Gemessener Unterschied zum Haus-Repro `SCRUM488AbsenceFixtureTest` (heute **10/10 green**, testRunId `707WU00001avr4m`, inkl. trigger-getriebener Inserts unter runAs(eingesetzter User)): der **Grant-State** — Fixture-User halten `SCRUM457_AbsenceRead` + `SCRUM457_AbsenceWrite` (Fixture-Kommentar, Probes 3/4: ohne die Grants stirbt der Probe-Insert mit 'Access to entity Absence__c denied'). Fix: `giveSalesGrants` in allen 3× 536-Testklassen spiegelt das jetzt (ee9f264).
- **F8 (Seed-Falle):** Ein expliziter `OwnerId` im Lead-**INSERT** überlebt nicht — `CreatedById` ist im before-insert-Trigger noch nicht gesetzt, `handPicked` wird false, die 487-Distribution überschreibt den Owner (gemessen in validate #3: rd01 bekam 'Country' statt 'Hand'/'Reassigned'). Haus-Pattern 487 (ac09 rot → Fix): **INSERT, dann UPDATE des Owner** (feuert markHandMove). `seedLeads` + rd02-active-Lead umgestellt (ee9f264).
- **F9 (Describe-Cache):** `getDescribe().isAccessible()` scheint über runAs-Blöcke in EINER Transaktion cache-getränkt: fls01 (negativ dann positiv, eine Methode) maß positiv false, obwohl fls03 (gleicher Bundle, eigene Transaktion) nachweislich den Bundle-Read nutzen konnte. Fix: fls01 → fls01a (negativ) + fls01b (positiv), je eigene Transaktion (ee9f264). **Verifikation steht aus** (Live-Testlauf läuft).
- **F10 (Coverage-Batch):** `refreshForeignVisibility()` prüft GENAU `DiscountApprovalManager__c.Region__c` + `Rotation_Seq__c` — Trace_System granted KEINEN davon → ein nur-mit-Trace_System-User macht `loadFailed=true`. rd04 seedit mit solchem User (Insert-Trigger cached loadFailed) → Batch (warm cache, gleiche Tx) nimmt die D8-Schiene (Config_Zugang-Trace, kein Owner-Write) → deckt den loadFailed-Zweig (validate #3: 72,727 % < 75 %-Gate).
- **F11 (Set-Bind):** `Config.seedCounts` band `Set<Id>`/`Set<String>` direkt — genau das tmpVar1-Muster aus SCRUM-488. Auf List-Kopien umgestellt (ee9f264).
- **F12 (R-1, Review 24694, 2026-12-16):** `Lead.Country` hält in Test-Org **LänderNAMEN** (GROUP BY über 71 Leads: USA×19, France×1, Japan×1, Tai…×1 (gespeicherter Wert laut PO-Korrektur: „Taiwan“), null×49) — keine ISO-2-Codes. Das Feld-Label „e.g. DE,AT,CH" hätte Sales Ops ins falsche Format geleitet → AC1 wäre in Prod ein stiller No-Op (449-Muster in Metadaten-Form; Tests waren nur selbst-konsistent grün auf 'DE'). Fix (Metadaten + Doku, KEINE Logikänderung — Resolver matcht trim+upper exakt): Label/Description auf Namens-Form relabelt, `cm05_name_shaped_country_match` (Country='France' + Countries__c='France' schlägt das DACH-PLZ-Präfix), Design-Doku ADR-2 nachgezogen. **O-6 offen für PO:** falls die Website tatsächlich ISO-2 in Lead.Country schreibt, muss die Guidance umgestellt werden (Prod für Architect/Dev nicht lesbar; gemessen ist nur die Namens-Form).

- **F13 (O-6 beantwortet, PO 24696, 2026-12-16):** Prod-Readback (read-only GROUP BY, beide Orgs): Prod hält United States×19, France×1, Japan×1, Tai…×1, **null 0**; Test-Org hält **legacy „USA“** für dieselben 19 Leads — die Orgs streiten über GENAU diesen Wert. Konsequenz: Fixtures + Feld-Guidance folgen der **Prod-Form**, nicht den Test-Org-Legacy-Zeilen; „Taiwan“ exakt (Review-Shorthand „Tai“ wäre ein falscher Config-String). Parser-Check: `Config` L143–144 trimt+uppered JEDEM Komma-Eintrag → Leerzeichen nach Kommas unkritisch (gemessen am Source). Fixture-Sweep: `'DE,AT,CH'`→`'Germany, Austria, Switzerland'`, `'NL,BE'`→`'Netherlands, Belgium'`, `'US'`→`'United States'` (unmapped Fall-through in cm02), alle `Country='DE'`/`'NL'`→`'Germany'`/`'Netherlands'`; `'France'` unverändert (beide Orgs identisch). **Varianten-Toleranz („USA“ vs „United States“) = offene Architect-Entscheidung, nicht Teil von R-1.**

- **F14 (Round-2-Blocker, 2026-12-16, probe-gemessen):** Die prescribed Test-only-Fixes aus Review Round 2 sind **nicht durchführbar**. Probe `SCRUM536ProbeConvert` (Test-Org, run `707WU00001axKqw`; wieder aus Org UND Worktree gelöscht): Form A `setOwnerId(User)` + `Database.convertLead` → **FAIL**, Form B UPDATE-Seed (queue→user) + convert → **FAIL**, beide mit identischem Fehler: `CANNOT_INSERT_UPDATE_ACTIVATE_ENTITY … LeadOwnerDistribution: data changed by trigger for field Previous owner: id value of incorrect type: 00GWU00000PS1pB2AT`. Form C (runAs blanker User ohne PS) PASS **nur**, weil der Config-Load fehlschlägt (loadFailed) → Lead nie queue-eigen — kein Fix. **Root cause:** `Owner_Prev__c` = `Lookup(User)` (referenceTo=User), aber der 536-Handler setzt `OwnerId = fallbackQueueId` (Group, Präfix 00G); `markHandMove` L176 schreibt `nu.Owner_Prev__c = before` → Group-Id im User-Lookup = Save-Time-Rejection, der try/catch (L182–184) fängt sie **nicht** (keine Apex-Exception). **Produktions-Defekt:** Lead aus `SalesOps_Fallback` heraus holen (queue→user) crasht identisch → Queue ist eine Ein-Way-Falle, AC4-Verletzung. Eingeführt durch den 536-Wechsel `fallbackUserId` (Person, 487) → `fallbackQueueId` (Queue, 536); `markHandMove`/`Owner_Prev__c` nicht mitangepasst. **Auflösung:** an Architect eskaliert (Jira-Kommentar 24700, Ticket reassigned + Spalte „In Überprüfung“); Minimalvorschlag = Typ-Guard in `markHandMove` (`Owner_Prev__c` nur schreiben, wenn `before` ein User ist; Traceability bleibt über `Owner_Distribution__c` erhalten). Die 13 ConvertLead-Test-Fixes + 3 Kleinbefunde + ADR-2-Addendum warten auf diese Entscheidung.

## Entscheidungen (aus Design, hier zur Erinnerung)
- D1: Country-first, Postal-Fallback (ADR-2). Kollision zweier Regionen pro Land → `'?!'`-Suffix, zählbar.
- D2: Queue ersetzt Fallback-Person. `SalesLeadFallback__c.Fallback_User__c`-Feld + PS-Einträge **bleiben** (Drift-Gate), Code liest sie nicht mehr.
- D3: Redistribution = Batch + stündlicher Scheduler (Haus-Pattern 483), kein User-Trigger.
- D4: `redistributionRun`-Transaktionsflag: ohne ihn stempelt `markHandMove` die Owner-Writes des Batches als 'Hand' → leads dauerhaft geschützt (AC13-Kollisions).
- D5: Absence-Read einmal pro Transaktion (Cache-Pattern 487).
- D6: Kein zweites Roster — `DiscountApprovalManager__c` (Rep__c, Region__c, Rotation_Seq__c) + `Absence__c` wie sie sind.
- D8: Last resort weder Rep noch Queue lesbar → nur `Owner_Distribution__c='Config_Zugang'`, Owner unangetastet. **Jetzt durch rd04 getestet (Insert- UND Batch-Pfad).**

## Status
- [x] Phase 1 Felder + Picklist (70b2c89)
- [x] Apex core: Config/Service/Handler rewritten; LeadRedistributionBatch + Scheduler (+metas 62.0)
- [x] PS erweitert: Config_Set (+Countries__c, +Rep__c, +DAM-CRUD), Config_Read (+Countries__c), Trace_System (+2 classAccesses, +Absence-Read, +Countries-Read)
- [x] Queue `SalesOps_Fallback` + Report `Sales/SCRUM536_Lead_Fairness` + ListView-Spalte Countries__c
- [x] 487-Tests adaptiert: ac01/ac02/ac10 erwarten jetzt die QUEUE (`fallbackQueueId()`-Helper); fallbackUser-Fixture entfernt; FlsTest-Kommentare korrigiert; BulkTest UNVERÄNDERT
- [x] Neue Tests: CountryMappingTest (cm01–cm04), AbsenceSkipTest (as01–as05), RedistributionTest (rd01–rd04), FairDistributionFlsTest (fls01a/fls01b/fls02/fls03)
- [x] **VOLLSTÄNDIGES PACKAGEauf Test-Org deployed (NoTestRun, exit 0, 2026-12-16):** alle Klassen, Countries__c, Picklist, ListView, 3 PS, Queue, Report — live
- [x] Validate-Runden 1–3 abgeschlossen (Fehlerlisten in F7/F8/F9 + Descriptions 255, SOQL-Bind-Expresssion, reserved words — alle gefixt)
- [x] Live-Testlauf: **34/34 grün** (run `707WU00001avuxk`: 32/34 → Fixes as01 (ADR-2: 'Country' nicht 'Region') + rd02 (Cache-Reset vor Batch — Production = eigene Transaktion) → Re-Run 9/9). Coverage: Trigger 100 %, Config 86 %, Service 88 %, Handler 81 %, Batch 88 %, Scheduler 100 % (Gate ≥ 75 % ✓)
- [x] Org-Readback: 3 PS zugewiesen (fls-check.sh: devops-agent@cline.test + meerwais.osmani@resourceful-bear-6f1u4j.com), Queue `SalesOps_Fallback` live (SobjectType Lead, Id 00GWU00000PS1pB2AT), Report live (Id 00OWU00000SGxSD2A1). **Offen für DevOps (Design S1–S3):** Queue-Mitglieder, `System.schedule` Cron `0 35 * * * ?`, Report-Ordnerfreigabe
- [x] Push + PR #269 + Jira-Handoff an Architect (2026-12-16, Head b951157)
- [x] R-1-Fix (Review 24694): Feld-Relabel Namens-Form + cm05 + Design-Doku ADR-2 + Notizen F12 — Commit `e312453`; validate `0AfWU00000dzqDp0AI` (6 Tests, 0 Failures); Deploy `0AfWU00000dzt9B0AQ` Succeeded; Live-Run `707WU00001awExI` **6/6 green** (cm05 Name-Shape Pass)
- [x] O-6-Nachschärfung (PO 24696): Feld-Description auf Prod-Form + Fixture-Sweep (Germany/Netherlands/United States-Namen) in allen 4× 536-Testklassen — Commit `cca655f`; validate `0AfWU00000dzu5F0AQ` (19 Tests, 0 Failures); Deploy `0AfWU00000dzuEv0AI` Succeeded; Live-Run `707WU00001awMcC` **19/19 green**
- [ ] **Round-2-Blocker (F14):** Owner_Prev__c/Queue-Defekt — an Architect eskaliert (Kommentar 24700, reassign + Spalte Review); 13 ConvertLead-Test-Fixes + 3 Kleinbefunde + ADR-2-Addendum warten auf Architekturentscheidung

## Iterations-Loop (etabliert, Memory-konform)
`deploy start --test-level NoTestRun` → `sf apex run test -t <Klasse> … --code-coverage` (wiederhole `-t` pro Klasse!). Grund: Tests, die NEUE-PS-Metadaten assertieren, laufen bei Deploy-mit-Tests gegen stale PS rot (Memory: SCRUM-526-Lektion); nach Live-Deploy misst der Lauf die echten Grants.

## Deploy-Reihenfolge (erledigt)
1. Felder zuerst ✓ (im selben Deploy — SFDX sortiert selbst)
2. ~~validate RunSpecifiedTests~~ → 3 Runden, alle Befunde gefixt (F7–F11)
3. `deploy start` ✓ (NoTestRun, exit 0) — Live-Tests laufen separat (Loop oben)

## Stolperfallen (aus Memory, hier konkret)
- `--tests` Liste: COMMA ODER SPACE-quoted = EIN Name → pro Klasse ein `--tests`-Flag; bei `apex run test`: `-t` pro Klasse wiederholen.
- Testklassen, die neue/geänderte Felder anfassen, MÜSSEN `System.runAs` enthalten (FLS-Gate CI).
- Business-DML unter runAs(PS-User), User+PSA-Setup außerhalb (Mixed DML: Setup DML strikt zuerst, späteres DML unter einem statischen Closer).
- `Database.convertLead` ist BUSINESS-DML → muss INNERHALB eines `System.runAs` laufen. Konvertierung im Admin-Kontext nach runAs-Lead-DML → `MIXED_DML_OPERATION` gegen das frühere PSA-Setup (Haus 476: PSA strikt zuerst, gesamte Business-DML inkl. Konvertierung unter einem runAs; Konvertierer = neuer Owner via `setOwnerId`).
- `sf`-Output über head/tail pipe → Exit-Code-Maskierung; ohne Pipe laufen.
- JSON-Output von sf hat Update-Notice davor → `raw[raw.find('{'):]`.
- `sf apex run test` ohne `--wait` gibt nur testRunId zurück (asynchron) — `--wait <min>` streamt das Ergebnis.
- Descriptions in PS/Report: max 255 Zeichen (validate #1: 'data value too large').
- SOQL bindet NUR Variablen, keine Ausdrücke (`'%' + tag + '%'` inline = Compile-Fehler; Pattern vorher in lokale Variable).
- Deaktivierung im Test: `update new User(Id=…, IsActive=false)` (frisches sObject, Haus 459) — cached Instanz schreibt Username neu → Trailhead-VR.
- Apex-Reservwörter als Identifier: `end`, `when`, `bulk`, `after` → endDate/whenLabel etc.

## F14-Fix-Runde (Architect-Review 2026-12-16, ADR-3) — Status
- **Guard (Item 1):** Handler `markHandMove` — `if (before == null || before.getSObjectType() == Schema.User.SObjectType) { nu.Owner_Prev__c = before; }`. Andere Stempel (Change_On/Hand/Distributed=false) laufen vorbehaltlos. ✓
- **Round-Trip rd05 (Item 2):** `SCRUM536RedistributionTest.rd05_queue_to_user_handmove_and_convert` — (1) queue→user Hand-Move: Update erfolgreich, Stempel 'Hand', Owner_Prev bleibt null; (2) queue-eigener Lead konvertiert per `setOwnerId(reps[1])`. ✓
- **ConvertLead-Fixes (Item 3):** 386/453/476 je `lc.setOwnerId(UserInfo.getUserId())`. **516 NICHT betroffen**: Lead unter runAs(u) mit nur psRead → Config_Zugang-Tier → kein Owner-Write → user-eigen; Konvertierung unter runAs(admin()) sauber. ✓
- **Kleinbefunde (Item 4):** Countries__c-Desc + Design L57 + CountryMappingTest-Header L19 = „Taiwan"; AbsenceSkipTest L221 Country='Germany'; Config L140 „country names". ✓
- **ADR-Addenda (Item 5):** Design-Doku ADR-2 (keine Varianten-Toleranz) + ADR-3 (Typ-Guard + verworfene Alternativen). ✓
- **Item 6 (erledigt):** `manifest/scr536-f14-round.xml` → validate #1 FAILED (Compile: rd05-Assertion Doppel-Quotes → Single-Quote, `9699ba3`) → validate #2/#3 SUCCEEDED (65 Tests, 0 Fail) → deploy NoTestRun SUCCEEDED (`0AfWU00000e0CGf0AM`, 9 comps, live) → **Live-Run FAILED: rd05 `MIXED_DML_OPERATION`** (convertLead im Admin-Kontext nach runAs-Lead-DML vs. setup PSA) → **FIX `4ab991e`: convertLead inside `System.runAs(reps[1])`** (Haus 476) → RedistributionTest live 5/5 → **full Live-Run 66/66 Passed (`707WU00001az7nR`)** → pushed `4ab991e` → CI pending.
- **Coverage (Live-Run, geänderte 536-Klassen):** Handler 79/97 = **81 %** (ADR-3-Guard L175-185 ist covered; ungedeckt = vorbestehende Error-/Edge-Zweige), Config 91 %, Service 88 %, Batch 88 %, Scheduler 100 %, Trigger 100 %. Org-weit 35 %, Test-Run 53 %.

### Drift-Gate-Nachlauf (Prod-Validierung, CI-Run 49916931005, Head 6bccf14): rd05-Land
- Prod-Org Drift Gate **rot**: `scripts/ci-prod-validate.sh --org Prod-Org --test-level RunLocalTests` — die Prod-Validierung fährt ALLE lokalen Tests, auch rd05.
- **Gating-Fehler (der Einzige):** rd05 `System.DmlException … FIELD_INTEGRITY_EXCEPTION, There's a problem with this country` am Lead-**Insert** — der synthetische Wert `Country='TestUnmapped536'` wird von Prod abgelehnt (Save-Time-Validierung, vor dem Trigger). **Test-Org grün ≠ prod-validate grün** (morial: SCRUM-526-Muster).
- **Nicht gating (erwartet, keine Aktion):** `SCRUM441RueckrufwunschInsert2000Test.ac3…` steht in `ci/prod-known-test-failures.txt` (SCRUM-500, extern, „not this ticket"); `SCRUM449OpportunityRiskTest.ac7…` = „cannot see new fields yet — expected before release".
- **Fix:** rd05 nutzt jetzt `Country='Italy'`. Begründung: (a) **valide in Prod** — CountryMappingTest fährt 'Germany'/'France'/'Netherlands'/'United States' und ist Prod-grün, Italy = gleiche westeuropäische Kategorie einer vollen Country-Picklist; (b) **keine 536-BizCountry** (nicht in DACH=Germany/Austria/Switzerland, Benelux=Netherlands/Belgium, France, US, Japan, Tai…/Taiwan) → bleibt unmatched → Fallback-Queue, org-unabhängig wie der originale Fake-Wert; (c) Lead hat keinen PostalCode → `resolveRegionByCountry` gibt null (Service L73-76 handhabt null/leer), `resolveRegion(null)` → null → Queue (Handler L92-96).
- **Beleg im Test-Org:** SCRUM536RedistributionTest **5/5 Passed** (`707WU00001azhCk`, deploy `0AfWU00000e0GLt0AM`). Prod-Verifikation = der nächste CI-Run nach Push (Drift Gate ~28 min).
- **Kein** known-failures-Eintrag (Architect-Anweisung) — der Fix macht rd05 prod-fähig statt den Fehler zu parken.

### Handoff-Readiness (2026-12-16, nach Drift-Gate-Fix 'Italy')
- **Aktueller Head:** `1cf6379` (gepusht zu origin). **Neuer CI-Run:** `49925113342` (Drift Gate ~28 min; Watcher `proc_04fe555cfb7f`, notify_on_complete).
- **PS-Readback (erledigt, live abgefragt — für den Handoff-Kommentar):** 536 nutzt 3× SCRUM487-PS wieder — `Config_Set`, `Config_Read`, `Trace_System`. `PermissionSetAssignment`: alle drei → `devops-agent@cline.test` (CLI-User) UND `meerwais.osmani@resourceful-bear-6f1u4j.com` (menschliches Testkonto / Ticket-Reporter). Feld-Readback: `SELECT Id, Countries__c FROM SalesRegionAssignment__c` → Query OK (Feld für die Config_Read haltende Session sichtbar, kein FLS-Fehler), rows: 0 (Config-Tabelle leer — erwarteter Test-Org-Zustand; rd05 verlässt darauf). Der „assigned to nobody"-Fehlermodus ist damit empirisch ausgeschlossen.
- **Query-Falle:** `PermissionSet.DeveloperName` ist für diesen CLI-User „No such column" (Standard- UND Tooling-API) — stattdessen `PermissionSet.Name` (Label, bei diesen PS gleich DeveloperName) + `Assignee.Username` verwenden.
- **Handoff (gated auf Drift-Gate grün):** 4 Aktionen — Jira-Kommentar (PR #269, Branch, Test-Org-Deploy-Bestätigung, PS-Readback, Coverage, Drift-Gate-Fix), Reassign an Architect-Agent, Transition „In Überprüfung" (id 31), Ping an architect-agent.
- **NICHT pushen, solange Drift-Gate-Run 49925113342 in_progress ist** (ein Push bricht den laufenden CI ab).

### Handoff AUSGEFÜHRT (2026-12-17 00:2x)
- CI-Run `49925113342` (Head `1cf6379`): **completed/success — alle 5 Checks grün, inkl. Prod-Org Drift Gate.** Der 'Italy'-Fix hat den rd05-FIELD_INTEGRITY_EXCEPTION in der Prod-Validierung behoben.
- **4-Aktions-Handoff an Architect-Agent:** (1) Jira-Kommentar **24704** (PR #269, Branch, Test-Org-Deploy, PS-Readback, Coverage, Drift-Gate-Fix, was zu prüfen ist) ✓; (2) Reassign → **architect-agent** (Readback: assignee.display_name = architect-agent) ✓; (3) Transition → **„In Überprüfung"** (id 31, Readback: status.name) ✓; (4) Ping → **nicht möglich**: `message_agent` ist in dieser Telegram-DM-Sitzung nicht verfügbar (nicht in der Tool-Liste, kein messaging-Connector via tool_search) und dies ist kein Gruppenraum (@-Mention-Weg entfällt). Sachlich gemeldet an Fino; Nachfolger ist architect-agent.
- **Lokaler Commit `0e0b51c` (Notizen) NICHT gepusht** — ein Push würde den bereits grünen Branch-CI neu starten (~28 min); der Handoff ist in Jira autoritativ, die Notizen sind Arbeitsdokument.
