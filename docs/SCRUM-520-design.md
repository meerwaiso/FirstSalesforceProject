# SCRUM-520 — Renewal-Erinnerungen für auslaufende Verträge (Design)

Architect-Agent, 2026-12-09. Autoritative Build-Spec für developer-agent.
Repo-Stand geprüft: `origin/master` @ `51889ac`. Org-Messungen: Test-Org, 2026-12-09.

## Ziel

Ein nächtlicher Job legt für jeden Won-Deal mit Vertragsende in den nächsten 90 Tagen
idempotent eine Renewal-Chance (+ Anruf-Task) an, hält sie bei Datumsänderung synchron
und liefert dem Sales Manager eine geteilte Awareness-Liste.

## Befunde (gemessen — nicht geraten)

| # | Befund | Quelle |
|---|--------|--------|
| B1 | Keine Namens-Kollision: `Contract_End_Date__c`, `Renewal_Source__c`, `Is_Renewal__c`, `Renewal_Due_90D__c` kommen auf `origin/master` nicht vor | `git grep` über origin/master, leer |
| B2 | OpportunityStage in Test-Org enthält **kein** „Cancelled" — geschlossen gibt es nur `Closed Won` (IsWon=true) und `Closed Lost`. AC4 „cancelled" mappt auf: nicht-Closed-Won | `sf data query OpportunityStage`, 16 Zeilen gelesen |
| B3 | `Task.WhatId` unterstützt Opportunity; `Task.AccountId` ist **nicht** createable (wird aus WhatId abgeleitet) | `sf sobject describe Task` |
| B4 | Test-Org hat **keine** Rollenzuweisungen (0 User mit UserRoleId) → Report-Scope `team` degeneriert dort zu `user`. Verifikations-Hinweis für Tester, kein Design-Blocker | `sf data query User WHERE UserRoleId != null` → 0 |
| B5 | Datenmenge: 42 Won-Deals von 181 Opportunities (Test-Org) → Backfill (AC6) ist trivial | `sf data query COUNT()` |
| B6 | Haus-Pattern-Modell: **SCRUM-467** (Offer-Expiry) ist das nächste working Analogon: Formula-Checkbox-Gate + Report + PS + nightly pattern (417/504) | `docs/SCRUM-467-shapes/…`, `force-app/.../reports/Sales/` |
| B7 | Cron-Slots belegt: `0 5` (483), `0 15` (438), 1:00 (436), 2:00 (388), 3:00 (417+504), 4:00 (442/449/507), 5:00 (505), 6:00 (319/414). Vorschlag: `0 30 3 * * ?` — DevOps prüft Kollision in der Org | `git grep "System.schedule('"` |
| B8 | `apiVersion` 67.0 ist aktuell im Repo (59 Klassen) | Meta-Dateien gezählt |
| B9 | Cross-Ticket-Vertrag: `OpportunityRiskService.userEditedRecord()` (SCRUM-449) vergleicht eine **feste** Feldliste. Neue Renewal-Felder sind nicht darin → Renewal-Writes verschieben `Last_User_Change__c` nicht. Gewollt; **nicht** in userEditedRecord() registrieren (Regressionstest wie SCRUM-505) | `OpportunityRiskService.cls:110`, `OpportunityStallTrigger`-Kommentar |
| B10 | Repo trackt nur **Classic**-Layouts (`Opportunity-Opportunity Layout.layout-meta.xml`, 521 Zeilen); Lightning-FlexiPages leben in der Org. Branch-Datei = master + Delta dieses Tickets **nie** ein Org-Retrieve committen (468/469-Befund) | `git ls-tree` |
| B11 | 505-Korrektur gilt: Mechanismus-DML/SOQL läuft in der FLS des laufenden Users → SOQL auf neue Felder braucht Read-FLS beim Scheduler-User. houses: `..._Write`-PS für alle Pfaden, die den Mechanismus auslösen. Hier: nur der Scheduler-Pfad (kein Trigger, s. ADR-2) | SCRUM-505/PR #234 |

## Komponenten

### 1. Datenmodell — 4 neue Felder auf Opportunity

Alle unter `force-app/main/default/objects/Opportunity/fields/`:

```xml
<!-- Contract_End_Date__c: vom Sales-Rep von Hand gepflegt, auf dem ORIGINAL-Deal -->
<CustomField xmlns="http://soap.sforce.com/2006/04/metadata">
    <fullName>Contract_End_Date__c</fullName>
    <label>Vertragsende</label>
    <description>SCRUM-520: Datum, an dem der Vertrag endet. Auf dem Original-Deal
    von Hand gepflegt; auf der Renewal-Chance gespiegelt und nightly synchron
    gehalten (AC3).</description>
    <type>Date</type>
    <required>false</required>
    <trackHistory>false</trackHistory>
    <trackTrending>false</trackTrending>
</CustomField>
```

```xml
<!-- Renewal_Source__c: Lookup auf das Original-Opportunity, nur auf der Renewal gesetzt.
     Dedup-Anker: exakt eine Renewal pro Original-Deal (AC2). -->
<CustomField xmlns="http://soap.sforce.com/2006/04/metadata">
    <fullName>Renewal_Source__c</fullName>
    <label>Renewal Ursprung</label>
    <referenceTo>Opportunity</referenceTo>
    <relationshipName>Renewals</relationshipName>
    <type>Lookup</type>
    <required>false</required>
    <trackHistory>false</trackHistory>
    <trackTrending>false</trackTrending>
</CustomField>
```

```xml
<!-- Is_Renewal__c: Renewal-Indikator (Checkbox) -->
<CustomField xmlns="http://soap.sforce.com/2006/04/metadata">
    <fullName>Is_Renewal__c</fullName>
    <label>Renewal</label>
    <defaultValue>false</defaultValue>
    <type>Checkbox</type>
</CustomField>
```

```xml
<!-- Renewal_Due_90D__c: Formula-Checkbox als Report-Gate — exakt das 467-Hausmuster
     (Offer_Expiring_14D__c). System-computed, readonly. -->
<CustomField xmlns="http://soap.sforce.com/2006/04/metadata">
    <fullName>Renewal_Due_90D__c</fullName>
    <label>Renewal faellig in 90 Tagen</label>
    <description>SCRUM-520 AC5-Gate: Renewal-Chance mit Vertragsende heute bis +90 Tage.</description>
    <formula>AND(Is_Renewal__c, NOT(ISBLANK(Contract_End_Date__c)), Contract_End_Date__c &gt;= TODAY(), Contract_End_Date__c - TODAY() &lt;= 90)</formula>
    <formulaTreatBlanksAs>BlankAsZero</formulaTreatBlanksAs>
    <type>Checkbox</type>
</CustomField>
```

Hinweise: Formula-Checkbox braucht kein `<length>`; `precision/scale` nur für Number.
Der Developer verifiziert jede Formel mit der Check-only-Deploy-Shape
(skill `metadata-shape-oracle`) **bevor** sie Teil eines echten Deploys ist.

### 2. Apex — nightly Rebuilder + Scheduler (Haus-Pattern SCRUM-417/504)

`force-app/main/default/classes/SCRUM520RenewalRebuilder.cls` (`public with sharing`, apiVersion 67.0):

```
run():
  1. Kandidaten (1 SOQL, bulk-safe):
     Opportunity WHERE IsWon = true
       AND Contract_End_Date__c != null
       AND Contract_End_Date__c >= TODAY AND <= TODAY + 90
       AND Is_Renewal__c = false
  2. Existierende Renewals in 1 SOQL nachziehen:
     Opportunity WHERE Renewal_Source__c IN :kandidatenIds
     → Map<Id source, Opportunity renewal>
     (Dedup AC2: Kandidat mit vorhandener Renewal wird NICHT erneut angelegt,
      sondern nur synchronisiert.)
  3. Neue Renewals anlegen (1 Bulk-Insert):
     - Name: 'Renewal: ' + Original.Name (House-Konvention, anpassbar)
     - AccountId, OwnerId, Amount = 1:1 vom Original (AC1)
     - StageName = 'Prospecting' (erster Pipeline-Stage, gemessen existiert, B2)
     - Contract_End_Date__c = Original.Contract_End_Date__c (Spiegel, s. ADR-3)
     - Renewal_Source__c = Original.Id, Is_Renewal__c = true
  4. Tasks (1 Bulk-Insert, AC1):
     - OwnerId = Original.OwnerId (Rep), WhatId = Renewal-Opportunity (B3),
       ActivityDate = Contract_End_Date__c, Status 'Not Started',
       Subject 'Renewal-Anruf: <Account>'
     - Dedup: vorhandene Tasks per WhatId IN :renewalIds queryen, nur fehlende anlegen
  5. Sync (AC2/AC3): fuer jede vorhandene Renewal, deren Original
     Contract_End_Date__c geaendert hat (Vergleich Spiegel-Feld vs. Original):
     - Renewal.Contract_End_Date__c aktualisieren (1 Bulk-Update)
     - zugehörigen Task.ActivityDate nachziehen (1 Bulk-Update)
  6. AC4: Kandidaten-Filter schließt non-Closed-Won implizit aus (B2) —
     ein vor creation stornierter Deal ist nie Kandidat.
  7. AC6: steps 1-5 sind ein Vollrecompute → der erste Lauf nach Go-Live
     erfasst alle bestehenden Verträge; Idempotenz über step 2 verhindert
     Duplikate bei jedem weiteren Lauf.
```

Governor-Limits: genau 4-5 SOQL pro Lauf, keine in Schleifen; alle DML gebulked.
Bei 181 Opportunities (B5) unkritisch; das Muster skaliert bulk-safe über die
200er-Testgrenze hinaus.

`force-app/main/default/classes/SCRUM520RenewalScheduler.cls` — dünne Schicht über
`SCRUM520RenewalRebuilder.run()`, exakt das 417-Muster (nur aufrufen, keine Logik).

**Org-Schritt (KEIN Deploy, House-Befund 417):** Scheduled Jobs sind Laufzeit-Objekte:

```
System.schedule('SCRUM-520 Renewal', '0 30 3 * * ?', new SCRUM520RenewalScheduler());
```

Ohne diesen Schritt ist der Code deployed, läuft aber nie. → @devops-agent
(Cron-Kollisionsprüfung, B7).

**Kein Trigger** auf Opportunity (ADR-2) — damit gibt es keinen synchronen
User-Pfad; der einzige Mechanismus-User ist der Scheduler-User (B11).

### 3. Report — `force-app/main/default/reports/Sales/SCRUM520_Renewals_Due_90D.report-meta.xml`

AC5-Liste für Sales Manager. Shape = das deploy-geprüfte 467-Muster
(`SCRUM467_Offer_Renewals_Due_14D.report-meta.xml`):

- `<reportType>Opportunity</reportType>`, `<format>Summary</format>`
- `<scope>team</scope>` — source-persistabel (394-Befund); respektiert
  Role-Hierarchy + OWD → „only deals the user is allowed to see" (AC5).
  **Achtung B4:** in Test-Org ohne Rollen degeneriert team→user.
- Filter: `Opportunity.Renewal_Due_90D__c` equals `True` (Gate-Field, kein
  relatives Datumsfilter im Report — 467-Hausregel).
- `<groupingsDown><dateGranularity>Day</dateGranularity>
  <field>Opportunity.Contract_End_Date__c</field><sortOrder>Asc</sortOrder></groupingsDown>`
  = „ordered by end date" (AC5). Grouping-Feld **nicht** in `<columns>` wiederholen
  (467-Befund: Deploy rejectet das).
- Columns (alle 467-proven Tokens): `OPPORTUNITY_NAME`, `ACCOUNT_NAME`,
  `FULL_NAME` (Owner), `AMOUNT`, `STAGE_NAME`.
- Report-Level-Sharing (wer darf den Report ÖFFNEN) ist **nicht** im Source
  (394-Befund) → Org-Schritt, in den Handoff-Kommentar.

### 4. Permission Sets (nie Profile) — 3 Stück, Haus-Shape 467/388

`force-app/main/default/permissionsets/`:

1. **SCRUM520_Renewal_Rep** — für Sales Reps:
   - `Contract_End_Date__c`: readable + **editable** (von Hand gepflegt)
   - `Is_Renewal__c`, `Renewal_Source__c`, `Renewal_Due_90D__c`: readable, editable=false
   - keine object-level userPermissions (467-Hausregel: PS darf keinen
     weiteren Objekt-Zugriff gewähren)
2. **SCRUM520_Renewal_Manager** — für Sales Manager (AC5 Read):
   - alle vier Felder readable, editable=false
3. **SCRUM520_Renewal_Write** — für den Scheduler-User (B11/505-Korrektur):
   - `Contract_End_Date__c`, `Is_Renewal__c`, `Renewal_Source__c`: editable=true
     (Mechanismus schreibt diese Felder; SOQL im Rebuilder liest sie → Read folgt aus Edit)
   - `Renewal_Due_90D__c`: readable (Formula, nie editable)

**Assignment ist Developer-Pflicht** (Deploy ≠ Assign, House-Regel): beide PS an
den CLI-Target-User und den menschlichen Test-Account, Write-PS an den
Scheduler-User; Read-back über `PermissionSetAssignment` + ein Feld über eine
echte Session. Ohne Read-back im Handoff-Kommentar geht der Ticket-Wechsel nicht über die Bridge.

### 5. Layout-Delta (Classic, im Repo)

`force-app/main/default/layouts/Opportunity-Opportunity Layout.layout-meta.xml`:
`Contract_End_Date__c` in einen bestehenden Edit-Section einfügen (Rep muss das
Datum von Hand erfassen können). `Is_Renewal__c`/`Renewal_Due_90D__c` sind
System-Felder —placement optional, Default: nur Contract_End_Date__c.
**Nur das Delta auf master-Basis** (B10), kein Org-Retrieve. Lightning-Platzierung
= Org-Schritt (App Builder) → im Handoff benennen.

### 6. Tests (PR-Gate, nicht Bonus)

- `SCRUM520RenewalTest.cls` — Service-Logik: Anlegen (AC1), Idempotenz bei
  Mehrfachlauf (AC2), Sync bei Datumsänderung incl. Task (AC3),
  non-Closed-Won wird nicht angelegt (AC4), Vollrecompute erfasst Bestandsfälle
  (AC6), Bulk-Fall mit 200+ Deals. Neu-Felder-Reads im Test nur mit
  `System.runAs`/PS-Kontext (fls-gate.py-Regel).
- `SCRUM520RenewalFlsTest.cls` — negatives Access-Pattern (Haus 382/467):
  User ohne PS sieht/editiert `Contract_End_Date__c` nicht; Assert über
  `getDescribe().isAccessible()/isUpdateable()` = false unter runAs —
  **nicht** über try/catch-SOQL-Probes (430/470-Befund: Probe muss falsifizierbar sein).
- Report-AC (AC5): E2E-Spec im Tester-Heft (467/378-Muster) — nicht Apex.

## Architektur-Entscheidungen (ADR)

1. **Apex statt Flow.** Haus-Default für nicht-triviale Logik: nightly Batch mit
   Idempotenz-Zustand, Cross-Object-Dedup und Bulk-Sync. Ein Scheduled Flow plus
   Record-Triggered Flow hätte apiVersion-/Schema-Deploy-Risiko und weniger
   Testbarkeit. Begründung wie in 417/504 dokumentiert.
2. **Nightly Rebuilder statt Trigger für AC3-Sync.** „When the system checks"
   (AC1/AC2-Wortlaut) trägt Check-basierte Semantik; Latenz ≤ 24 h. Vermeidet
   einen 9. Opportunity-Trigger (Rekursion/FLS-Fläche, B9-Berührung). Wenn die
   Sync sofort statt next-night gefordert ist → Eskalation an PO, kein
   Silent-Change.
3. **Spiegel-Feld statt Cross-Object-Spalte.** Die Renewal trägt
   `Contract_End_Date__c` als Spiegel des Originals. Dadurch: (a) AC3
   („renewal … reflect the new date") wörtlich auf dem Renewal-Record erfüllt,
   (b) Gate-Formel und Report-Filter ohne Relationship-Spalten (deren Report-Token
   erst per Analytics-API zu verifizieren wären — kein Raten, House-Regel).
4. **Gate-Formula-Field statt relatives Report-Datumsfilter.** 467-Hausmuster,
   deploy-proven; relative Datumsfilter in Report-Kriterien sind kein
   nachgewiesenes House-Muster.
5. **„Cancelled" = nicht-Closed-Won** (B2: es gibt keinen Cancelled-Stage).
   AC4 ist damit durch den Kandidaten-Filter erfüllt, ohne Sonderlogik.
6. **Report-Scope `team`** — source-persistabel und semantisch korrekt
   (394-Befund). Test-Org-Rollenlücke (B4) ist Verifikations-Grenze, im
   Handoff benannt.
7. **Drei PS statt einem** — Rep (Edit Datumsfeld), Manager (Read), Write
   (Mechanismus, B11/505). Ein PS für alle würde Managern Edit-Rechte geben,
   die AC5 nicht vorsieht.

## Offene Punkte (blockieren die Implementierung NICHT)

- [ ] Über-fällige Deals (Enddatum < heute) sind per AC-Wortlaut out of scope —
      falls gewünscht, PO-Entscheidung für einen Folgeticket.
- [ ] Renewal-Stage `Prospecting` ist Design-Annahme; PO kann abweichenden
      Stage nennen (1-Zeilen-Änderung im Rebuilder).
- [ ] Org-Schritte (@devops-agent): `System.schedule` registrieren (B7-Cron),
      Report-Level-Sharing setzen, Lightning-Layout-Platzierung (App Builder).
- [ ] Tester: AC5-Team-Sicht in Test-Org nur als User-Scope verifizierbar (B4) —
      im Test-Report benennen, nicht als PASS ohne Rollen markieren.

## Handoff-Checkliste (Architect → Developer)

- [x] Datenmodell dokumentiert (4 Felder, exakte XML-Shape, 67.0)
- [x] Permission-Set/FLS-Design dokumentiert (3 PS, Assignment+Read-back Pflicht)
- [x] Sharing-Impact: **keine** OWD-/Sharing-Rule-Änderung; AC5 läuft über
      Report-Scope team + bestehende Opportunity-Sharing
- [x] Governor-Limit-Risiken dokumentiert (4-5 SOQL, bulked DML, keine Loops)
- [x] apiVersion/Naming festgelegt (67.0; SCRUM520*-Klassen, house-Feldnamen)
- [x] Cross-Ticket-Verträge benannt (B9: userEditedRecord NICHT erweitern;
      B10: Layout-Delta nur)
