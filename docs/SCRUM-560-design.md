# SCRUM-560 — Besuchsinformation zu Kundenstandorten (Architektur-Design)

Status: freigegeben zur Implementierung. Author: architect-agent, 2026-12-24.
Basis: origin/master b34920f (SCRUM-555), Branch `feature/SCRUM-560-besuchsinformation`.
Dieses Dokument ist die autoritative Build-Spec. XML-Shapes unten sind vorbildlich;
die deployten Dateien sind maßgeblich (Jira-Markdown korrumpiert Doppel-Underlines).

## Ziel
Am Account die Besuchsinformation (Anmeldepflicht + Ansprechpartner, Schutzausrüstung,
Ankunftshinweis) erfassbar machen, den Änderungsnachweis automatisch führen und eine
geteilte Liste „Kunden mit Anmeldepflicht" bereitstellen.

## Komponenten (alle Pfade unter `force-app/main/default/`)

| # | Artefakt | Pfad |
|---|----------|------|
| 1 | 6 neue Account-Felder | `objects/Account/fields/Besuch_*.field-meta.xml` (Tabelle unten) |
| 2 | Validierungsregel | `objects/Account/validationRules/Besuch_Anmeldung_Ansprechpartner_Pflicht.validationRule-meta.xml` |
| 3 | Trigger + Handler | `triggers/AccountVisitInfoTrigger.trigger`, `classes/AccountVisitInfoHandler.cls` (+ -meta) |
| 4 | Permission Set | `permissionsets/SCRUM560_Besuchsinformation.permissionset-meta.xml` |
| 5 | Layouts (ALLE vier) | `layouts/Account-Account Layout.layout-meta.xml`, `…%28Sales%29…`, `…%28Support%29…`, `…%28Marketing%29…` |
| 6 | Report-Typ (base Account) | `reportTypes/SCRUM560_Besuchsinformation.reportType-meta.xml` |
| 7 | Report | `reports/Sales/SCRUM560_Kunden_Mit_Anmeldung_Erforderlich.report-meta.xml` |
| 8 | Tests | `classes/AccountVisitInfoTest.cls`, `classes/SCRUM560FlsTest.cls`, `tests/e2e/SCRUM-560-besuchsinformation.spec.ts` |

Kein Flow (ADR-1). Apex-Klassen: apiVersion 67.0 in `cls-meta.xml` (Haus, gemessen an
`DiscountApprovalService.cls-meta.xml`). Feld-/VR-/PS-/Layout-/CRT-/Report-XML ohne
apiVersion-Element, exakt wie die bestehenden Haus-Dateien (verifiziert:
`Last_Contact_Date__c.field-meta.xml`, `SCRUM555_Referenz_Set…`, `SCRUM555_Referenzkonto…`).

## Datenmodell — 6 neue Felder (Prefix `Besuch_`; Kollisionscheck: grep
„Besuch|Anmeldung|Schutzausr" in `objects/Account/fields/` = 0 Treffer, Commit b34920f)

| API-Name | Typ | Label | Pflege |
|----------|-----|-------|--------|
| `Besuch_Anmeldung_Erforderlich__c` | Checkbox, default false | Anmeldung erforderlich | User |
| `Besuch_Anmeldung_Ansprechpartner__c` | Text(255) | Ansprechpartner:in für die Anmeldung | User (PII!) |
| `Besuch_Schutzausruestung_Erforderlich__c` | Checkbox, default false | Schutzausrüstung erforderlich | User |
| `Besuch_Ankunftshinweis__c` | Text(255) | Ankunftshinweis | User |
| `Besuch_Aenderung_Am__c` | Date | Besuchsinformation geändert am | System |
| `Besuch_Aenderung_Von__c` | Text(255) | Besuchsinformation geändert von | System |

- Umlaute nur im Label (Haus: `Widerruf_Am`, `Letzte_Laeuve` → API = ae).
- `Besuch_Aenderung_Von__c` bewusst **Text, kein Lookup(User)** — Haus-Präzedenz
  SCRUM-504 ADR-2: keine Leseseitige User-FLS-Abhängigkeit. Snapshot
  `UserInfo.getName()` bei der Änderung.
- Help-Text auf `Besuch_Ankunftshinweis__c`: „Kurz halten (Parken, Eingang,
  Reception) — keine sensiblen Daten eintragen." (Datenklassifizierung PO-Kommentar).
- `required` bleibt false auf allen Feldern (Pflichtregel bedingt über VR;
  required-Felder sind fls-gate-exempt und plattformseitig nicht per PS setzbar — Haus 505a).

## Validierungsregel (AC2)

Shape = Haus `LockReason_PflichtBeiGesperrt` (Account, bereits deployt):

```xml
<errorConditionFormula>AND(Besuch_Anmeldung_Erforderlich__c, ISBLANK(Besuch_Anmeldung_Ansprechpartner__c))</errorConditionFormula>
<errorMessage>Bitte tragen Sie ein, wer für die Anmeldung Ansprechpartner:in ist, solange „Anmeldung erforderlich" gesetzt ist.</errorMessage>
```

`active=true`. ValRule wertet auf dem Endstand nach dem Before-Update-Trigger aus
(Haus-Kommentar LockReason_PflichtBeiGesperrt) — kein Eingriff in die Trigger-Logik nötig.

## Trigger + Handler (AC3/AC4, „niemals manuell")

`AccountVisitInfoTrigger`: `before insert, before update` auf Account, delegiert an
`AccountVisitInfoHandler` (Haus-Shape `AccountReferenzTrigger`/`AccountLockGuard`).
Eine Schleife über Trigger.new/old, **null SOQL** (Governor-Limits s. u.), kein DML
(Werte direkt auf Trigger.new-Records — Haus-Prinzip 555: „kein Extr-DML").

Logik pro Record:
1. `inputChanged` = Update: mind. eines der 4 User-Felder `IsChanged` · Insert: mind.
   eines der 4 User-Felder nicht blank.
2. `auditTouched` = Update: mind. eines der 2 System-Felder `IsChanged` · Insert:
   mind. eines nicht blank.
3. `auditTouched && !inputChanged` → `addError` auf beiden System-Feldern:
   „Besuchsinformation: Der Änderungsnachweis wird systemseitig geführt und kann
   nicht manuell geändert werden." (Haus-449-Muster `userEditedRecord()`, wie 555
   für System-Felder). Damit ist „niemals manuell" auch per API erzwungen, nicht nur
   per Layout.
4. `inputChanged` → `Besuch_Aenderung_Am__c = System.today()`,
   `Besuch_Aenderung_Von__c = UserInfo.getName()`.

Semantik-Entscheidung (AC-Übersetzung, im Handoff zu vermerken): Der Nachweis
repräsentiert „Besuchsinformation zuletzt (re-)erfasst/geändert von …". Auf dem
**Insert-Pfad** wird er gesetzt, wenn überhaupt Besuchsinformation mit angelegt wird
(leere Angaben → Felder bleiben leer, AC6). Auf Update gilt strikt: nur die 4
Besuchsfelder zählen — jede andere Accountänderung lässt den Nachweis unverändert
(AC4). Gleichzeitiges Ändern von Besuchsfeldern und (versuchtem) Manuell-Setzen der
Systemfelder: Regel 4 überschreibt, Regel 3 feuert nicht (inputChanged hat Vorrang).

## Permission-Set-Design (nie Profile; jedes neue Feld explizit — fls-gate)

Ein PS (kein `_System`-Split, ADR-3):

| PS |object|Zuweisung|
|----|------|---------|
| `SCRUM560_Besuchsinformation` | Account: allowRead+allowEdit (explizit, PO: „niemals implizit annehmen"; additiv zum Profil) | Test-Org: Developer weist zu an `devops-agent` + Meerwais Osmani; Prod: DevOps an `devops-agent@cline.de` + Meerwais Osmani. Read-back verpflichtend: `PermissionSetAssignment`-Query + ein Feld über echte Session (Haus-Regel, sechs Mal verpasst). |

fieldPermissions — **alle 6 Felder**, Read+Edit auf jedem (fls-gate: jedes neue
Nicht-required-Feld braucht einen Eintrag; Haus-Lehre SCRUM-550: auch simple
Referenzen listen):

| Feld | readable | editable | Begründung editable |
|------|----------|----------|---------------------|
| Besuch_Anmeldung_Erforderlich__c | true | true | User-Pflege |
| Besuch_Anmeldung_Ansprechpartner__c | true | true | User-Pflege (PII — nur über dieses PS zugänglich) |
| Besuch_Schutzausruestung_Erforderlich__c | true | true | User-Pflege |
| Besuch_Ankunftshinweis__c | true | true | User-Pflege |
| Besuch_Aenderung_Am__c | true | **true** | Trigger-DML läuft im FLS-Modus des agierenden Users (Haus 505, gemessen) — der schreibende Kontext ist der pflegende User selbst |
| Besuch_Aenderung_Von__c | true | **true** | wie oben |

„Niemals manuell" trotz editable=true: Layout `Readonly` (UI) + Trigger-addError-Guard
(API). Kein zweiter Schreibkontext existiert (kein Batch, kein Scheduler, keine
Integration — anders als 504 mit Rebuilder, daher hier kein `_System`-PS).

## Layouts (AC1)

Alle vier Account-Layouts (Präzedenz SCRUM-471 via 555-Komponententabelle).
Delta-Regel Haus 468/469: Branch-Datei = master + NUR dieses Ticket — niemals ein
Org-retrievedes Layout wholesale committen (Test-Org-Felder würde den Prod Drift
Gate röten). Insertion: am Ende des letzten bestehenden `layoutSections`-Blocks
bzw. in einen bestehenden Abschnitt ohne Unterabschnitt-Logik; Reihenfolge:
4 User-Felder (behavior `Edit`), dann 2 System-Felder (behavior `Readonly` —
Haus-Präzedenz 416/417 im Sales-Layout, verifiziert). Label-Spalten des Layouts
nicht anfassen.

⚠️ Befund (Haus, bestätigt): dieses SfDX-Projekt trackt nur Classic-Layouts;
Lightning-Record-Seite (FlexiPage) lebt in der Org. AC1 gilt für Classic via Repo;
Lightning-Sichtbarkeit = FLS (Repo) + App-Builder-Platzierung (**Org-Schritt**,
Vorschlag Owner: Developer in Test-Org, DevOps in Prod — oder explizit als
Nicht-Anforderung durch PO bestätigen lassen, da die AC „öffnen einen Kunden"
nicht kanalisiert). Im Review/Test benennen, damit der Tester beide UIs prüft.

## Liste „Kunden mit Anmeldepflicht" (AC5)

**Report, kein List View** — Haus-Befund SCRUM-557 (gemessen 2026-12-23, im
reportType-Kommentar verifiziert): der Standard-Report-Typ `AccountList` exposelt
nur 7 feste Spalten, Custom-Account-Felder fehlen dort; Filter darauf liefern
0 Zeilen. Haus-Präzedenz für Account-Listen mit Custom-Feldern: eigener
Report-Typ mit baseObject Account (SCRUM521, SCRUM555_Referenzkonto, SCRUM483).
Zusätzlich: List-View-Column-Tokens für Standardfelder (Name) sind ohne Org-Zugriff
nicht verifizierbar (ListViews nicht retrievebar, Haus 432) — der Report-Weg hat
die verifizierte Token-Quelle (reportType-Definition + Analytics-API).

### Report-Typ `SCRUM560_Besuchsinformation`
Shape geklont aus `SCRUM555_Referenzkonto.reportType-meta.xml` (baseObject Account,
category other, deployed true, Sections/Columns mit checkedByDefault/field/table +
masterLabel). Spalten (Reihenfolge = AC5):

| field | table |
|-------|-------|
| `Name` | Account |
| `Besuch_Anmeldung_Ansprechpartner__c` | Account |
| `Besuch_Schutzausruestung_Erforderlich__c` | Account |
| `Besuch_Aenderung_Am__c` | Account |

### Report `SCRUM560_Kunden_Mit_Anmeldung_Erforderlich` (Ordner `Sales`)
Shape geklont aus `Sales/SCRUM555_Nie_angefragte_Referenzkunden.report-meta.xml`:
- `<reportType>SCRUM560_Besuchsinformation__c</reportType>` — **mit `__c`-Suffix**,
  wie im 555-Report verifiziert.
- Spalten-Tokens: `Account$Name`, `Account$Besuch_Anmeldung_Ansprechpartner__c`,
  `Account$Besuch_Schutzausruestung_Erforderlich__c`, `Account$Besuch_Aenderung_Am__c`.
- Filter: `Account$Besuch_Anmeldung_Erforderlich__c` equals **`1`** (CRT-Haus-Präzedenz
  SCRUM483/555; Standard-Typen nutzen True — Kontexte unterscheiden sich, im
  555-Report-Kommentar dokumentiert).
- `<scope>organization</scope>` (Liste aller Kunden, nicht „meine"; Haus 477/555).
- `<format>Tabular</format>`, `showDetails=true`; KEINE groupingsDown
  (AC5 ist eine flache Liste; 555 nutzte Summary+Gruppierung, das ist dort
  AC-getrieben — hier nicht überdesignen).
- timeFrameFilter entfällt (kein Datum als Zeitbezug in AC5; `Besuch_Aenderung_Am__c`
  ist Ausgabespalte, nicht Filterspalte). Falls der Deploy die 555-Shape mit
  timeFrameFilter erzwingt: dateColumn muss eine Typ-Spalte sein (Haus 532) →
  `Account$CreatedDate`, INTERVAL_CUSTOM 2000-01-01…2099-12-31 (All-Zeit-Sicht,
  Haus 555/PO 24985). Developer entscheidet am Deploy-Report, nicht am Design.
- „Geteilte Liste": wer den Report öffnen darf, ist NICHT im Source (Haus-Befund
  477, in 555 bestätigt) → **Org-Schritt**: Ordner-Freigabe `Sales` für
  Vertriebs-/Service-Berechtigungen (Test-Org: Developer; Prod: DevOps im
  Release-Schritt). Im Handoff als Org-Schritt mit Read-back benennen.

## Architektur-Entscheidungen (ADR)

1. **Kein Flow.** Trigger-Logik (IsChanged-Deltas, Guard, Bulk) ist genau der
   Verzweigungs-/Bulk-Typ, für den Haus-Regel Apex over Flow gilt; Flows haben hier
   wiederholt Deploy-/Schema-Probleme verursacht (SCRUM-509 §ADR). Declarative
   Teile bleiben XML: Felder, VR, PS, Layouts, CRT, Report.
2. **Ansprechpartner als Text(255), kein Kontakt-Lookup.** (a) PO lässt die Form
   offen; (b) die anmeldeverantwortliche Person ist oft keine Salesforce-Kontakt
   (Empfang/Facility) — ein Lookup würde either leere Angaben erzwingen (dann
  conflictt die Pflichtregel mit der Realität) oder Kontakt-Anlagen nötig machen;
   (c) Haus-Präzedenz 555: Ansprechpartner-Felder am Account sind Text;
   (d) kein Cross-Objekt-Lookup → keine Contact-FLS-/Sharing-Abhängigkeit auf der
   Leseseite (analog 504 ADR-2 für User). Listen-Spalte zeigt den Text direkt.
3. **Ein PS, Audit-Felder editable=true.** Haus-Regel 505/550 (nach der 505-
   Korrektur): Mechanismus-Felder in JEDEM Kontext, der schreibt — hier existiert
   genau einer: der Trigger-Kontext des agierenden Users. 504 spaltete
   user-PS(editable=false)/System-PS, weil ein Rebuilder-Zweitkontext existierte;
   ohne diesen Zweitkontext wäre die Aufteilung reine Komplexität. „Niemals
   manuell" wird gegen die Seitenwirkung (API-Edit) per Trigger-Guard
   (addError, Haus 449/555) und per Layout-Readonly (UI, Haus 416/417)
   durchgesetzt — nicht per FLS.
4. **Insert-Pfad setzt den Nachweis** (s. Trigger-Semantik oben). AC3/AC4 decken
   den Update-Pfad ab; die Insert-Semantik schließt die Lücke, dass eine
   Initially erfasste Information ohne „wer/wann" in der Liste unattraktiv wäre.
   Kein Konflikt mit AC6 (leere Angaben → leerer Nachweis).
5. **Sharing: keine Änderung** (PO-Frage bestätigt/korrigiert: nicht korrigiert).
   Account-OWD und Sharing-Rules bleiben; die Besuchsfelder ändern keine
   Record-Sichtbarkeit, sondern nur Feld-Sichtbarkeit (FLS via PS). Report-/
   Ordner-Freigabe = Org-Schritt (oben).
6. **Datenklassifizierung:** Ansprechpartner-Text = personenbezogen (Name, ggf.
   Telefon) → Zugriff ausschließlich über `SCRUM560_Besuchsinformation` (kein
   Profil-Edit, kein Read-PS ohne dieses Feld — ein Getrennt-Lesen wie 555
   Read/Set ist hier nicht gefordert: AC1 gibt Pflege an ALLE Vertriebs-/
   Service-Anwender:innen frei). Ankunftshinweis: Help-Text „kurz halten".
7. **Governor-Limits:** Trigger = eine Schleife, null SOQL, kein DML, kein
   Collection-Alloc über die Record-Zahl hinaus → bulk-sicher bis 200/10k.
   VR = deklarativ. Report/CRT = keine Limit-Themen. Mixed DML: nicht betroffen
   (kein Setup-DML im Pfad).

## Tests (PR-Gate, nicht Bonus — Haus-Lehre SCRUM-359/555)

| Artefakt | Deckt ab | Kern-Assertions |
|----------|----------|------------------|
| `AccountVisitInfoTest.cls` (@isTest, sObject-Varianten) | AC2, AC3, AC4, AC6, Guard | (a) Update nur `Name` (oder `BillingCity`) → beide System-Felder unverändert; (b) Update `Besuch_Ankunftshinweis__c` → `Besuch_Aenderung_Am__c` = today, `…_Von__c` = RunningUser-Name; (c) `Anmeldung=Erforderlich` ohne Ansprechpartner → DML wirft DmlException mit VR-Message; mit Ansprechpartner → durch; (d) Insert ohne Besuchsfelder → Nachweise blank; (e) manueller System-Feld-Edit ohne Input-Änderung → DmlException (Guard); (f) Bulk: 200 Accounts in einem Update → 200 Nachweise gesetzt, keine Limits. |
| `SCRUM560FlsTest.cls` (NICHT without sharing) | AC7 Negativtest | runAs-Zweitnutzer ohne PS: `Besuch_Anmeldung_Erforderlich__c.getDescribe().isAccessible()==false` und `isUpdateable()==false`; SOQL-Probe auf das Feld wirft (nur SELECT in den try — Haus-Lehre 430/470); positiver Gegenprobe: User mit PS sieht/editiert ( Zuweisung im Test via PermissionSetAssignment-DML ist Setup-DML → separater Proof, Haus: Mixed DML 438/442/483). |
| `tests/e2e/SCRUM-560-besuchsinformation.spec.ts` | AC5 (Report), AC1 (UI) | frontdoor.jsp-Auth via globalSetup/storageState (Pflicht-Regel, skill `salesforce-playwright-session`); Report öffnen, Filter wirkt (nur Zeilen mit Anmeldung=true), 4 Spalten present; Locator pro Element proben, kein `networkidle` auf Lightning. |

Test-Org-Test-Run: nur `--test-level RunSpecifiedTests --tests <eigene Klassen>`
(Haus-Regel: ein breiter Run pro Org gleichzeitig).

## Offene Punkte (blockieren die Implementierung NICHT)

- [ ] Lightning-Platzierung der Felder (App Builder) — Org-Schritt; Owner-Vorschlag:
      Developer (Test-Org) / DevOps (Prod). Falls PO die Lightning-Seite nicht
      verlangt (AC1 kanalisiert nicht), nur im Review benennen.
- [ ] Ordner-Freigabe `Sales` für Vertrieb/Service — Org-Schritt mit Read-back
      (Developer/Test-Org, DevOps/Prod).
- [ ] timeFrameFilter ja/nein je nach Deploy-Report des 555-Clones (Haus 532) —
      Developer-Entscheidung am ersten Deploy, dokumentiert im Handoff.
