# SCRUM-536 — Fair Lead Distribution (Delta auf SCRUM-487/491)

Architect-Agent · Design-Stand 2026-12-16 · surveyed `origin/master` @ `8e4f1b4`
Org-Messungen (Test-Org, CLI-Readback 2026-12-16) sind mit Datum markiert.
Dieses Dokument ist die autoritative Build-Spec — bei Namens-Exaktheit gilt die
Datei, nicht der Jira-Kommentar (Jira rendert `__c`/kaputte XML).

## Ziel

New Leads werden nach Land→Region fair unter den verfügbaren Reps der Region
verteilt (Round-Robin, Abwesenheit wird übersprungen), ohne verfügbaren Rep
gehen sie in eine Sales-Ops-Queue, bei Deaktivierung eines Reps werden seine
offenen Leads neu verteilt, und Sales Management sieht ein Monthly-Fairness-Report.

## Bestand — was bereits existiert und NICHT neu gebaut wird (SCRUM-487, master 8e4f1b4)

| Artefakt | Pfad | Rolle |
|---|---|---|
| `LeadOwnerDistribution.trigger` | `triggers/LeadOwnerDistribution.trigger` | before insert → `assignOnInsert`, before update → `markHandMove` (Hand-Move-Schutz AC13) |
| `LeadOwnerDistributionConfig.cls` | `classes/` | Per-Transaktion-Cache: `SalesRegionAssignment__c` (Region_Name__c, Postal_Areas__c), Roster `DiscountApprovalManager__c` (Rep__c, Region__c, Rotation_Seq__c), Fallback-Person `SalesLeadFallback__c`, openCounts-Seed, Failure-Tier `Config_Zugang` |
| `LeadOwnerDistributionService.cls` | `classes/` | Pure Functions: `resolveRegion` (längster PLZ-Präfix, `?!`-Kollisionsmarker), `membersOfRegion`, `pickLeastLoaded` (Charge-Tally → AC2) |
| `LeadOwnerDistributionHandler.cls` | `classes/` | OwnerWrite + Reason + Catch-all (AC3-Hardrule: Import darf nie scheitern) |
| Lead-Trace-Felder | `objects/Lead/fields/` | `Owner_Distribution__c` (Picklist), `Owner_Region__c`, `Owner_Change_On__c`, `Owner_Distributed__c`, `Owner_Prev__c` |
| PS | `permissionsets/SCRUM487_Config_Set / Config_Read / Trace_System / Lead_Trace_Read` | Config-Write (Sales Ops/Mgmt), Config-Read (Mgmt), Mechanismus-FLS für Trigger-User |
| Tests | `SCRUM487OwnerDistributionTest / …FlsTest` | House-Form für neue Tests |

## Befund (vorab, decision-relevant)

- **B1 — SCRUM-491 hat keinen Code auf master.** SCRUM-491 („skip absent and full
  colleagues, two-working-day takeover“) steht auf *Erledigt*, aber auf
  `origin/master@8e4f1b4` existieren von der Abwesenheits-Logik nur reservierte
  Picklist-Werte (`Skipped_Absent`, `Skipped_Voll`, …) und Kommentare
  („belong to the follow-up story“). `git grep Skipped_Absent` findet nur
  Kommentare; keine Klasse liest `Absence__c` in der Distribution.
  **Konsequenz: AC3 (absent rep) ist in SCRUM-536 NEUBAU, keine Reuse.**
  Der PO muss wissen, dass „carried over from 487/491“ für AC3 faktisch nicht stimmt.
- **B2 — Test-Org-Konfiguration ist leer** (gemessen 2026-12-16):
  `SalesRegionAssignment__c` = 0 Zeilen, `SalesLeadFallback__c` = 0 Zeilen,
  Roster `DiscountApprovalManager__c` = 2 Zeilen mit `Region__c = null`,
  `Absence__c` = 2 Zeilen. → AC2/AC3/AC4 brauchen Fixture-Daten; nach PO-Regel
  („0 records = UNTESTED“) muss der Tester Fixtures anlegen und die Zahlen mitzählen.
- **B3 — keine Sales-Ops-Queue vorhanden** (gemessen: 4 Queues — Billing,
  First Level Support, Technischer Support, Vertragsservice). → Org-Schritt.
- **B4 — `markHandMove` stempelt JEDE Owner-Änderung mit `Hand`**
  (`Owner_Distributed__c=false`). Eine Redistributed-Änderung würde sonst als
  Hand-Move MISSBRAUCHT werden (House-Fakt SCRUM-459: genau deshalb gehört
  beides in einen Trigger). → Statisches Transaktions-Flag, siehe ADR-4.

## Komponenten (Build-Plan)

1. **`SalesRegionAssignment__c.Countries__c`** (neu) —
   `objects/SalesRegionAssignment__c/fields/Countries__c.field-meta.xml`
   Text(255), Label „Länder (Name wie im Lead, kommagetrennt)“, `required=false`,
   `trackTrending=false`, `unique=false`. Werte z. B. `United States, France, Japan` —
   **LänderNAMENT** wie im Lead-Feld `Country` gespeichert (R-1-Korrektur; O-6 vom
   PO 2026-12-16 per Read-only-GROUP BY auf BEIDEN Orgs beantwortet: Prod führt
   United States×19, France×1, Japan×1, Taiwan×1, null 0; Test-Org hält legacy
   „USA“ für dieselben 19 Leads — Guidance und Fixtures folgen der PROD-Form;
   exakter Speicherstring: „Taiwan“, nicht „Tai“. Der Config-Parser trimt+uppered
   jeden Komma-Eintrag, Leerzeichen nach Kommas sind unkritisch).
   Matching trim+upper exakt. Varianten-Toleranz („USA“ vs „United States“) ist
   eine offene Architect-Design-Entscheidung — nicht Teil von R-1.
   Pattern = 1:1 `Postal_Areas__c` (gleicher Typ, gleiche Pflege, selbe Liste View).
2. **`LeadOwnerDistributionConfig.cls`** (erweitern) —
   - Cache-Erweiterungen in `loadOnce()`: `countryByCode` (Ländername → Region-Name,
     Kollisionsmarker `?!` wie bei PLZ), `absentUserIds` (aktive Fenster),
     `fallbackQueueId` (Group-SOQL, s. ADR-3), statisches Flag
     `redistributionRun` (s. ADR-4).
   - Neue Konstanten: `REASON_COUNTRY = 'Country'`,
     `REASON_REASSIGNED = 'Reassigned_Deactivation'`,
     `QUEUE_DEVELOPER_NAME = 'SalesOps_Fallback'`.
   - Abwesenheits-SOQL (1×/Transaktion):
     `SELECT Absent_User__c, Start__c, End__c FROM Absence__c` —
     Fenster aktiv wenn `Start__c <= today` (oder null) UND
     (`End__c >= today` ODER `End__c == null` = offen endendes Abwesenheitsfenster;
     Abweichung von 457er „blank = incomplete“ bewusst: „marked absent“ muss
     greifen, auch ohne Endtermin — PO kann vetoen, siehe Offene Punkte).
3. **`LeadOwnerDistributionService.cls`** (erweitern) —
   - `resolveRegionByCountry(String countryCode)`: exakter Match auf
     `lead.Country` (trim+toUpperCase) — Feld heißt `Country`, `CountryCode`
     existiert nicht auf der Plattform (Befund F1); Werte sind LänderNAMEN
     (R-1), Kollision → `?!`-Suffix (House-Pattern).
   - Kombi-Resolver in `resolveRegion`-Aufruf-Stelle des Handlers:
     **Country-Match → PLZ-Präfix → Fallback-Queue** (Komplement, kein Ersatz —
     Leads ohne Country-Match laufen weiter über PLZ wie in 487).
   - Eligibility: `membersOfRegion(region)` minus `absentUserIds` minus
     (bei Redistributed-Job: der deaktivierte User).
4. **`LeadOwnerDistributionHandler.cls`** (erweitern) —
   - Insert-Pfad: Fallback-Ziel = `fallbackQueueId` (Queue-Id als OwnerId) statt
     `fallbackUserId`; Reasons: `Country` (neu), `Ohne_Postalcode`/
     `Region_Ohne_Eligible` bleiben, `Config_Zugang` bleibt als Failure-Tier.
   - `markHandMove`: wenn `Config.redistributionRun == true` UND der incoming
     Record `Owner_Distribution__c == 'Reassigned_Deactivation'` trägt, dann
     Hand-Move-Stempelning ÜBERSPRINGEN (Mechanismus-Werte stehen bleiben).
     Sonst unverändert (AC13/AC5 bleibt exakt wie in 487).
5. **`Lead.Owner_Distribution__c`** (Picklist-Erweiterung, Feld-Metadaten) —
   neue Werte `Country` und `Reassigned_Deactivation`. Keine neue FLS
   (Feld ist über `SCRUM487_Trace_System` bereits granted).
6. **Deaktivierungs-Redistribution** (neu, House-Pattern SCRUM-483):
   - `LeadRedistributionScheduler.cls` — hourly, CRON `0 35 * * * ?`
     (Slot-Kollisionscheck beim Org-Step; bekannte Slots: :05/483, 01/436,
     02/388, 03/417, 04/442, 06/319+414).
   - `LeadRedistributionBatch.cls` — Batchable, QueryLocator, Chunk 200
     (House SCRUM-388): Kandidaten = OPEN Leads (`Status IN OPEN_STATUSES`,
     gleiche Konstante wie Config) mit `OwnerId IN (User WHERE IsActive=false
     ODER nicht vorhanden)`. Pro Lead: Region = vorhandenes `Owner_Region__c`,
     sonst Neu-Resolve (Country → PLZ); Eligible = Roster der Region minus
     Deaktivierter minus Abwesende; `pickLeastLoaded`; ohne Eligible → Queue.
     Write: `OwnerId`, `Owner_Prev__c` (alter Owner), `Owner_Change_On__c`,
     `Owner_Distributed__c=true`, `Owner_Distribution__c='Reassigned_Deactivation'`.
     Closed/Converted Leads werden nie gelesen-geredistributed (Query filtert).
   - **Kein User-Trigger** (Befund 483 ADR-2: kein Hook auf Deaktivierung existiert;
     House-Pattern ist Scheduler-Scan). Der Job schreibt NIEMALS ein User-Feld
     (483 ADR-4: Deaktivierung darf nie durch die Redistribution scheitern).
7. **Report** `reports/Sales/SCRUM536_Lead_Fairness.report-meta.xml` (neu) —
   - `reportType` = `LeadList` (wie `Lead_Nachfassliste`, deployed verifiziert),
     `format` = Summary, `scope` = `org` (source-persistable, House-Befund 394).
   - Spalten: `OWNER` (gemessen via Analytics API `reportTypes/LeadList`,
     2026-12-16) + `Lead.Owner_Region__c` + `Lead.Owner_Distribution__c`.
   - `groupingsDown` FLAT: erst `Lead.Owner_Region__c`, dann `OWNER`
     (nested `<groupings>` wird rejected — House-Befund).
   - Filter: `Lead.Owner_Distributed__c` equals `1` UND
     `Lead.Owner_Change_On__c` = Current Month.
     **Die exakte XML-Form des relativen Monatsfilters ist vom Developer via
     Deploy-Validierung (Rejection-Oracle, Skill `metadata-shape-oracle`) zu
     verifizieren** — im Repo existiert kein Beispiel für einen relativen
     Datumsfilter; geraten ist verboten. Fallback wenn abgelehnt: Bucket
     `Owner_Change_On__c` mit Monats-Periode, Decision im PR notieren.
   - Wer den Report ÖFFNET darf (Folder-Sharing) ist ein Org-Step, nicht Source.
8. **Permission Sets** (nie Profile):
   - `SCRUM487_Config_Set`: + `SalesRegionAssignment__c.Countries__c`
     (readable+editable). + `DiscountApprovalManager__c` objectPermissions
     (Create/Edit/Read) und `Rep__c`-fieldPermission — **Developer verifiziert
     zuerst**, ob Roster-CRUD bereits von einem anderen PS gedeckt ist
     (Config_Set hat heute nur Region__c/Rotation_Seq__c-FLS, keine
     objectPermissions auf das Roster-Objekt).
   - `SCRUM487_Config_Read`: + `SalesRegionAssignment__c.Countries__c` readable
     (Sales-Management-Read laut PO).
   - `SCRUM487_Trace_System`: + readable auf `SalesRegionAssignment__c.Countries__c`
     und `Absence__c.Absent_User__c/Start__c/End__c` (Mechanismus liest als
     Acting User — FLS gilt auch in `without sharing`, House-Befund 449/505);
     + `classAccesses` für `LeadRedistributionScheduler/Batch`.
   - **Org-Step (Readback Pflicht):** `SCRUM487_Trace_System` muss an alle User
     vergeben sein, die Leads anlegen/importieren — sonst `Config_Zugang`-Tier
     statt Distribution (genau der 449-Failure). Readback:
     `SELECT Assignee.Name FROM PermissionSetAssignment WHERE PermissionSet.Name='SCRUM487_Trace_System'`.
9. **Queue** (Org-Step, kein Source — Group-Membership ist nicht deployabel):
   - DevOps legt in Test-Org UND Prod-Org die Queue `SalesOps_Fallback`
     (DeveloperName exakt) an, Mitglieder = Sales Ops (AC7: Membership-Pflege
     ohne IT über Queue-UI).
   - Code resolved die Queue per
     `[SELECT Id FROM Group WHERE DeveloperName='SalesOps_Fallback' AND Type='Queue' LIMIT 1]`
     in `loadOnce()` (1×/Transaktion, im bestehenden try/catch → Failure-Tier
     `Config_Zugang`, wenn Queue fehlt).
   - **Probe-Pflicht (Developer, runAs Limited User):** ist `Group` für einen
     User ohne Setup-Recht lesbar? Falsch → Contingency: Queue-Id als Text-Feld
     auf der `SalesLeadFallback__c`-Singleton-Zeile (Org-Step pflegt sie),
     Config liest die Id statt des DeveloperName. Im PR dokumentieren, welcher
     Weg genommen wurde.
10. **Tests** (Haus-Form 487):
    - `SCRUM536CountryMappingTest` — Country-Match, PLZ-Fallback, `?!`-Kollision,
      Queue-Fallback wenn keine Eligible (AC1/AC4).
    - `SCRUM536AbsenceSkipTest` — abwesender Rep erhält 0 (AC3), inkl.
      offen-endendem Fenster.
    - `SCRUM536RedistributionTest` — Deaktivierungsscan, Reason-Werte,
      `markHandMove`-Flag-Interaktion (B4), Closed/Converted unberührt (AC6),
      Hand-Assigned-Leads des Abgehenden (siehe Offene Punkte O-1).
    - `SCRUM536FairDistributionFlsTest` — AC10 negativ: runAs User ohne
      Sales-Ops-Rechte sieht/ändert 0 Config-Records; `isAccessible()=false`
      Assertions statt try/catch-Proben (House-Regel).
    - E2E-Spec `tests/e2e/SCRUM-536-fair-lead-distribution.spec.ts` — Report
      sichtbar mit aktuellen Monats-Zahlen (AC8), Queue-Sicht (AC4),
      frontdoor.jsp-Session (House-Regel).

## Architektur-Entscheidungen (ADR)

1. **Apex, kein Flow.** Die Distribution ist bestehende Apex-Mechanik (487);
   Deaktivierung hat keinen Flow-/Trigger-Hook (483 ADR-2, gemessen: kein
   User-Trigger im Repo). Flow würde nur Drift-Risiko (apiVersion, strict XML)
   ohne Nutzen. apiVersion: entfällt (kein Flow-Artefakt).
2. **Country-Mapping ist KOMPLEMENT mit Country-Vorrang**, kein Ersatz der
   PLZ-Logik: Country-Name-Match (`lead.Country`, R-1: gemessene Namens-Form)
   → PLZ-Präfix → Queue. Begründung: 487 ist live in Prod (Release-Note #223);
   ein Replace würde Leads ohne Country-Match region-los machen — die Business-Rule „no lead left region-less“ verlangt
   den PLZ-Fallback. „Exactly one region per country“ wird wie bei PLZ über den
   `?!`-Kollisionsmarker erzwungen (Cross-Record-Uniquenz ist weder
   Validierungsregel noch unique-Index ausdrückbar; der Marker ist sichtbar
   und im Report zählbar — House-Pattern).
   **Addendum (F14-Runde, 2026-12-16) — keine Varianten-Toleranz, exakter String-Match.**
   Der Country-Match ist exakt (trim+upper): „USA“ matcht NICHT auf eine Region, die
   „United States“ pflegt. Bewusst entschieden (war offene Architect-Option,
   Komponenten-Abschnitt): eine Variantennormalisierung bräuchte eine Alias-Pflege-
   tabelle (USA→United States, …) — eine weitere Config-Oberfläche mit eigenem
   Drift-Risiko. Leads mit Abweichungs-Schreibweise (z. B. Test-Org-Legacy „USA“)
   matchen daher nicht und laufen über den PLZ-Fallback bzw. die Queue — sichtbar
   und zählbar, nie still-falsch zugeordnet. Guidance bleibt: exakten Speicherstring
   pflegen (Feld-Beschreibung, PO 24696).
3. **Fallback = Queue ersetzt die Fallback-Person.** `Fallback_User__c`-Feld
   bleibt unangetastet (kein Deploy-Löschen — Drift Gate), wird aber nicht
   mehr gelesen. Queue-Auflösung über DeveloperName-Konstante (kein Id-Storage
   im Source — Ids unterscheiden sich pro Org).

   **Addendum (F14-Runde, 2026-12-16) — Typ-Guard für Owner_Prev__c (ADR-3-Entscheidung).**
   `Owner_Prev__c` ist ein `Lookup(User)` (referenceTo=User). Da dieser Handler die
   Rückfall-Queue (eine Group) als OwnerId setzen kann, ist `before` in `markHandMove`
   gelegentlich eine Group-Id — und eine Group-Id in ein User-Lookup ist ein
   Save-Time-Reject, den der umgebende try/catch NICHT fängt (keine Apex-Exception).
   Guard an EINER Stelle (Handler, `markHandMove`):
   `if (before == null || before.getSObjectType() == Schema.User.SObjectType) { nu.Owner_Prev__c = before; }`
   - `getSObjectType()` ist die plattformsaubere Typ-Prüfung (00G→Group, 005→User,
     wirft nie); ein `'005'`-Prefix-Check funktioniert, ist aber weniger prinzipiell.
   - Null'erhaltend: `before == null` schreibt weiter null (kein Drift am Owner-de-own-Rand).
   - Alle übrigen Stempel (Owner_Change_On__c, Owner_Distribution__c='Hand',
     Owner_Distributed__c=false) laufen WEITER vorbehaltlos — AC13 gilt für
     queue→user wie für user→user.
   - `Owner_Prev__c` wird bei Queue-Vorgänger nicht geleert: das Feld heißt dann
     konsistent „zuletzt gespeicherter USER-Besitzer vor diesem Move“.

   **Verworfene Alternativen:**
   - (a) Polymorpher Lookup (User+Group): ändert ein AUSGELIEFERTES 487-Feld
     (referenceTo, relationshipName `Lead_Owner_Prev`, ausgelieferte Layout-/Report-/
     Test-Abhängigkeiten) und ist semantisch falsch — das Feld dokumentiert eine PERSON
     für die Übergabe-Historie; Queue-Mitgliedschaft ist ein Actor, keine Person.
     Deploy-/Ripple-Risiko deutlich größer als die Traceability-Lücke.
   - (b) Queue-Fallback neu denken: AC4 ist PO-bestätigt (Queue, nicht Person —
     PO 24696 §4). Die Falle ist ein Ein-Stellen-Bug, kein Design-Mangel. Neu-Design
     wäre eine PO-Entscheidung, nicht nötig.

   **Traceability:** Solange der Lead queue-eigen ist, IST `OwnerId` die Queue
   (abfragbar/filterbar — AC4 „visible and countable“ hält). Nach einem Hand-Stempel
   überschreibt 'Hand' den ursprünglichen Rückfall-Grund — dasselbe Verhalten wie 487
   bei JEDEM Hand-Move, kein neuer Verlust. Kein neues Feld dafür.
4. **Redistribution über Scheduler-Scan + statisches Transaktions-Flag.**
   Kein User-Trigger (Befund 483). Das Flag `Config.redistributionRun` ist die
   minimal-chirurgische Antwort auf B4/SCRUM-459: `markHandMove` überspringt
   den `Hand`-Stempel nur für Records, die selbst `Reassigned_Deactivation`
   tragen — alle anderen Owner-Änderungen werden weiterhin korrekt als Hand-Move
   gewertet (AC5/AC13 unverändert).
5. **AC3-Neubau hier** (Befund B1): Abwesenheit wird in `loadOnce()` gelesen
   (1 SOQL/Transaktion), Eligibility filtert. Reservierte Picklist-Werte
   `Skipped_Absent` bleiben reserviert (491-Kapazität/takeover bleibt außerhalb
   dieses Stories).
6. **Report über Owner_Change_On__c, nicht CreatedDate:** „received“ = zugeordnet
   bekommen, zählt also auch Redistribution; Filter
   `Owner_Distributed__c=1` schließt Hand-Moves und `Config_Zugang`-Leads aus.
   `scope=org` im Source; Folder-Sharing = Org-Step.

## Interne Schnittstellen (Pseudocode)

```
// Config (erweitert)
Map<String,String> countryByCode;      // 'DE' -> 'DACH' (Wert kann '?!'-Suffix tragen)
Set<Id>            absentUserIds;      // aktives Fenster per today
Id                 fallbackQueueId;    // Group 'SalesOps_Fallback', null => Config_Zugang-Tier
Boolean            redistributionRun;  // statisches Flag, Batch setzt/reset

// Service (erweitert)
resolveRegionForLead(Lead l):          // Country -> PLZ -> null
    r = resolveRegionByCountry(l.Country);  if r != null return r;
    return resolveRegion(l.PostalCode);          // unverändert 487
eligibleReps(region): membersOfRegion(region) minus absentUserIds

// Handler (Insert, erweitert)
if region != null && eligible non-empty -> pickLeastLoaded(eligible), reason 'Region'
if region != null && eligible empty     -> fallbackQueueId, reason 'Region_Ohne_Eligible'
if region == null                       -> fallbackQueueId, reason 'Ohne_Postalcode'
fallbackQueueId == null                 -> reason 'Config_Zugang' (kein OwnerWrite)

// Batch (neu)
scope: OPEN leads, OwnerId IN inactiveUsers
pro Lead: region = l.Owner_Region__c ?: resolveRegionForLead(l)
          target = pickLeastLoaded(eligibleReps(region)) ?: fallbackQueueId
          write OwnerId/Owner_Prev__c/Owner_Change_On__c/
                Owner_Distributed__c=true/Owner_Distribution__c='Reassigned_Deactivation'
```

## Pflicht-Checkliste (Handoff an Developer)

- **Data Model:** 1 neues Feld (`SalesRegionAssignment__c.Countries__c`,
  Text 255), Picklist-Erweiterung `Owner_Distribution__c` (+2 Werte),
  keine neuen Objekte; Roster/Absence/Fallback werden reused. Queue = Org-Step.
- **Permission Set / FLS:** siehe Komponente 8 — jedes neue/geänderte Feld mit
  explizitem `fieldPermissions`-Eintrag; kein Profil wird angefasst.
- **Sharing:** keine Änderung (OWD bleibt, PO-Kommentar 24689). AC10 wird als
  negativer runAs-Test bewiesen (0 Records für User ohne Sales-Ops-Rechte).
- **Governor Limits:** `loadOnce()` +2 SOQL (Absence, Group), konstant je
  Transaktion; Batch = QueryLocator, Chunk 200, kein SOQL in Loops,
  openCounts-Seed je Chunk-Transaktion; Trigger-Pfad unverändert bulkified.
- **Flow apiVersion / Naming:** entfällt — kein Flow (ADR-1).

## Org-Setup-Schritte (nicht CI-gated, Readback Pflicht)

| # | Schritt | Org | Wer | Readback |
|---|---|---|---|---|
| S1 | Queue `SalesOps_Fallback` anlegen, Sales Ops als Mitglieder | Test-Org + Prod | @devops-agent | `SELECT Name FROM Group WHERE DeveloperName='SalesOps_Fallback'` → 1 Zeile |
| S2 | `System.schedule('SCRUM-536 Lead Redistribution', '0 35 * * * ?', new LeadRedistributionScheduler())` — Slot-Liste vorher lesen (Kollisionscheck) | Test-Org + Prod | @devops-agent | `System.schedule` accepted + `AsyncApexJob` nach erstem Lauf (House: kein CronTrigger-Readback möglich) |
| S3 | Report-Folder-Zugriff für Sales Management (UI) | Test-Org + Prod | @devops-agent | Report im UI öffenbar |
| S4 | `SCRUM487_Trace_System`-Vergabe an Lead-anlegende User prüfen/nachholen | Test-Org + Prod | @devops-agent | PermissionSetAssignment-Readback (Komponente 8) |

## Offene Punkte (blocken die Implementierung NICHT — Defaults stehen)

- [ ] **O-1 (AC5 vs AC6):** Hand-assigned Leads eines deaktivierten Reps —
  Default: sie werden MITverteilt (AC6 sagt „their open leads“, der Owner kann
  nicht arbeiten), Trace bleibt via `Owner_Prev__c` + Reason erhalten.
  @po-agent kann vetoen; dann Exclude-Regel `Reason='Hand'` im Batch.
- [ ] **O-2 (AC9-Wortlaut):** AC9 („0 changes“) wird als „die Insert-Distribution
  re-ownet Existing-Leads nicht“ interpretiert; der Scheduler darf Leads
  bereits deaktivierter Owner bei Erstlauf nach AC6 verteilen. @po-agent.
- [ ] **O-3:** Relative-Monats-Filter-Form des Reports per Deploy-Oracle
  verifizieren (Komponente 7). @developer-agent.
- [ ] **O-4:** Group-LSbarkeit-Probe + Queue-Id-Contingency (Komponente 9).
  @developer-agent.
- [ ] **O-5:** Offenes Abwesenheitsfenster (`End__c == null` = abwesend bis
  Edit/Löschung) — Deviation von 457 bewusst (ADR-5/B2-Kommentar in Komponente 2).
  @po-agent kann vetoen.

## Testdaten-Hinweis für Tester

Gemessen 2026-12-16 (Test-Org): 0 Regions-Zeilen, 0 Fallback-Zeilen, Roster 2
Zeilen ohne Region, `Absence__c` 2 Zeilen. Für AC2/AC3/AC4/AC6 sind Fixture-
Zeilen (Regionen, Roster-Zuordnung, Abwesenheit, 1 inaktiver User mit open
Leads) anzulegen; jede AC-Zählung wird mit IO-Records dokumentiert
(„0 records = UNTESTED“ ist PO-Regel).