# SCRUM-504 — Technisches Design

**Architect-Agent, 2026-12-04** · Branch `feature/SCRUM-504-last-contact` · Status: design complete → Implementierung
Ticket: „Last-contact overview for customers on the customer page" (Story, High)
Befund-Notizen (Org-/Repo-Verifizierung mit Kommandos): `docs/SCRUM-504-notizen.md`

## Ziel

Der Account-Manager sieht auf jeder Kunden-Seite auf einen Blick, wann, wie (Kanal) und von wem
der Kunde zuletzt kontaktiert wurde — und findet in einer Liste genau seine eigenen Kunden, die
mehr als 90 Tage keinen abgeschlossenen Kontakt hatten oder nie kontaktiert wurden.

## Bestätigung der Objekt-Beteiligung (vom Ticket gefordert: „Architect confirms in design")

- **Account**: Ja — trägt 3 neue, systemgepflegte Rollup-Felder (Datenmodell unten).
- **Task**: Ja — Quelle für Calls/E-Mails (Typ-Filter `Call`/`Email`, `Status='Completed'`).
- **Event**: Ja — Quelle für Termine („Meeting"; zählt, wenn Ende in der Vergangenheit).
- **User**: Ja, **nur schreibseitig** — der Handler liest `User.Name` im System-Kontext und
  snapshotet es in `Last_Contact_By__c`. **Keine** Leseseitige User-Abhängigkeit
  (kein `__r.Name`-Traversal im Controller): im House gibt es keine Präzedenz für
  User-Relationship-Anzeige (git grep `__r.Name` über lwc/ und classes/ = 0 Treffer) und
  die User-FLS für Standard-User ist nicht bewiesen. Trade-off: Name altert bei Rename —
  akzeptiert (Kontakthistorie = Snapshot-Semantik, „wer hat damals kontaktiert").
- **Kunde = Account**: bestätigt — Haus-Präzedenz: `Company_Size__c` (SCRUM-476) beschreibt das Account-Feld als „Employee-size band of **the customer**“; der Inaktiv-Marker sitzt ebenfalls auf Account (SCRUM-388). Ein separates Kunden-Objekt existiert nicht.
- **Keine Aktivitäts-Details im Overview**: Betreff/Body von Task/Event werden nirgends gelesen oder gerendert — nur Datum, Kanal, „von“ (PO-Kommentar 24258: keine neue Kunden-PII).
- **Inaktiv-Marker** (Ticket: „Architect finds the exact field, never guesses"):
  **`Account.Is_Inactive__c`** — verifiziert via Tooling-API in beiden Orgs + Prod-Readback
  + `scripts/fls-check.sh` (Befund-Notizen #1–2). Bestehendes Feld, unverändert.

## Datenmodell (alle auf Account, systemgepflegt — von Hand nicht änderbar)

### 1. `Last_Contact_Date__c` — Date (Template: 413 `Last_Real_Contact_Date__c`, wortgleich)

```xml
<?xml version="1.0" encoding="UTF-8"?>
<CustomField xmlns="http://soap.sforce.com/2006/04/metadata">
    <fullName>Last_Contact_Date__c</fullName>
    <description>Datum der neuesten ZAEHLENDEN Aktivitaet (abgeschlossener Call-/E-Mail-Task oder beendeter Termin) auf dem Account, gemessen an der ActivityDate (SCRUM-504). Ausschliesslich systemgepflegt (AccountLastContactHandler/Rebuilder); von Hand nicht aenderbar. Blank = nie kontaktiert. Nicht zu verwechseln mit dem Standardfeld LastActivityDate (jeder Aktivitaetstyp, platform-eigen).</description>
    <label>Letzter Kontakt</label>
    <required>false</required>
    <trackHistory>false</trackHistory>
    <trackTrending>false</trackTrending>
    <type>Date</type>
    <unique>false</unique>
</CustomField>
```

### 2. `Last_Contact_Channel__c` — Picklist (Template: 476 `Company_Size__c`, verifiziert)

```xml
<?xml version="1.0" encoding="UTF-8"?>
<CustomField xmlns="http://soap.sforce.com/2006/04/metadata">
    <fullName>Last_Contact_Channel__c</fullName>
    <description>Kanal des letzten Kontakts (SCRUM-504): Anruf, E-Mail oder Termin. Ausschliesslich systemgepflegt (AccountLastContactHandler/Rebuilder). Blank = nie kontaktiert. Fullnames entsprechen den Task.Type-Werten Call/Email; Meetings tragen den Kanonwert Meeting.</description>
    <externalId>false</externalId>
    <label>Letzter Kontakt - Kanal</label>
    <required>false</required>
    <trackTrending>false</trackTrending>
    <type>Picklist</type>
    <valueSet>
        <valueSetDefinition>
            <sorted>false</sorted>
            <value><fullName>Call</fullName><default>false</default><label>Anruf</label></value>
            <value><fullName>Email</fullName><default>false</default><label>E-Mail</label></value>
            <value><fullName>Meeting</fullName><default>false</default><label>Termin</label></value>
        </valueSetDefinition>
    </valueSet>
</CustomField>
```

### 3. `Last_Contact_By__c` — Text(255), Name-Snapshot

```xml
<?xml version="1.0" encoding="UTF-8"?>
<CustomField xmlns="http://soap.sforce.com/2006/04/metadata">
    <fullName>Last_Contact_By__c</fullName>
    <description>Name des Benutzers, der die zaehlende Aktivitaet traegt (Aktions-User = OwnerId der Aktivitaet, SCRUM-504), als Snapshot bei der Aggregation. Ausschliesslich systemgepflegt. Blank = nie kontaktiert/unbekannt. Bewusst kein Lookup(User): keine Leseseitige User-FLS-Abhaengigkeit (ADR-2).</description>
    <externalId>false</externalId>
    <label>Letzter Kontakt - von</label>
    <required>false</required>
    <trackTrending>false</trackTrending>
    <type>Text</type>
    <length>255</length>
    <unique>false</unique>
</CustomField>
```

Text-Shape (type+length) ist Standard-Form; der Developer beweist alle drei Shapes per
check-only-`deploy validate --async` + `deploy report` (Skill `metadata-shape-oracle`)
bevor der Voll-Deploy läuft. **Kein Formula-Feld** für „Handlungsbedarf" (ADR-3).

Zulässige Task-Werte `Type IN ('Call','Email')` und `Status='Completed'`: bewiesen durch
SCRUM-413 (CI-grüne Tests inserten genau diese Werte; 413-Feld-Description nennt sie).
**Nicht** per CLI-SOQL proton (Type ist FLS-invisible für den CLI-User — Befund-Notizen).

## Zählregeln und Winner-Kür (Handler-Kern)

**Zählende Task:** `Type IN ('Call','Email') && Status='Completed' && WhatId != null && ActivityDate != null`.
Geplante/offene Tasks (z. B. `Status='Not Started'`) zählen **nie** (AC4).

**Zählendes Event:** `WhatId != null && ActivityDate != null && (EndDateTime <= now || (EndDateTime = null && ActivityDate <= TODAY))`.
- Termin mit Ende in der Zukunft/Zukunft heute (nicht beendeter Termin): zählt nicht (AC4).
- Beendeter Termin: zählt ab Moment des Endes — live über den Trigger (wenn die Activity
  nachträglich angelegt/ändert wird) und über den Nachtlauf (zeitbasierter Übergang, ADR-4).
- All-Day-Event (EndDateTime null, falls die Org diese Repräsentation nutzt): zählt ab seinem
  Activity-Tag. Die tatsächliche Repräsentation verifiziert der Developer in Test-Org
  (0 Events im Org — Befund-Notizen); die Regel ist für beide Repräsentationen korrekt.

**Winner pro Account:** Zeile mit maximalem `(ActivityDate, Id-String)` — bei gleichem Datum
gewinnt der höhere Id-String. Beobachtung in Test-Org: Event-Ids (`00U…`) > Task-Ids
(`00T…`/`00Q…`) → bei Gleichstand gewinnt der Termin. Id-Reihenfolge ≠ Erstellreihenfolge
(SCRUM-476-Wording-Regel — nicht als „neuer" interpretieren).
**Kanal:** Task → `Type`; Event → `Meeting`. **„Von":** `OwnerId` der Winner-Zeile
(Aktions-User = Zugewiesener; nicht CreatedById — Vertipper/Assistenten-Fälle) → Name-Snapshot.
**Verlinkungsregel:** `WhatId` → Account (PO-Vorschlag im Ticket). Kontakt-Aktivitäten
(only `WhoId`) gehören auf Contact-Ebene = SCRUM-413-Domäne; falls PO sie mitzählen will:
eine WHERE-Klausel im Handler (413-ADR-3-Präzedenz) — Offener Punkt, nicht blockierend.

**Zweistufige Queries (AC9-Bound, aktivitätsmengen-unabhängig):**
- Phase A (Aggregat, 1 Zeile pro Account): `SELECT WhatId, MAX(ActivityDate) d FROM Task/Event … GROUP BY WhatId`
- Phase B (Details nur für Max-Daten): `… WHERE WhatId IN :ids AND ActivityDate IN :maxDates …`
- Then: 1 Account-Select (aktuelle Werte + mustWrite-Vergleich), 1 User-Select (Namen der Winner-Owner), **1 DML** (nur geänderte Accounts, mustWrite-Guard).
- **Bound pro `recompute()`-Aufruf: ≤ 6 SOQL + ≤ 1 DML** — unabhängig von der Aktivitätszahl
  (Vorschlag für den PO-confirmierten AC9-Schwellenwert; Tests messen `Limits`-Delta).
- mustWrite-Guard: 2. Lauf ohne Datenänderung = 0 Writes → Nachtlauf idempotent (413/442-Muster).

## Komponenten

| # | Artefakt | Verantwortung |
|---|----------|---------------|
| 1 | `AccountLastContactHandler.cls` | `without sharing`; `static recompute(Set<Id>)`: zweistufig Task+Event, Winner-Kür, mustWrite, 1 DML. Oberste Logik — Trigger UND Batch rufen nur ihn auf. |
| 2 | `AccountLastContactTaskTrigger.trigger` | after insert/update/delete auf Task; Change-Detection (Superset, mustWrite schützt): Insert `zählend → add WhatId`; Delete `old.Type IN ('Call','Email') && old.WhatId!=null → add`; Update `Zählfähigkeit-Wechsel || WhatId/Type/Status/ActivityDate/OwnerId geändert → add` (beide Seiten, wenn WhatId!=null). Ein Handler-Aufruf pro Trigger (Bulk-sicher). |
| 3 | `AccountLastContactEventTrigger.trigger` | after insert/update/delete auf Event; wie #2 mit `contributes(e) = WhatId!=null && ActivityDate!=null`; Update tracked zusätzlich `EndDateTime`. |
| 4 | `AccountLastContactRebuilder.cls` | Batchable `without sharing`, Chunk 200 Accounts (Template 413/403), `runOnce()`, `finish()` No-op; ruft nur `recompute()`. |
| 5 | `AccountLastContactScheduler.cls` | `global … implements Schedulable` (Template 388): `execute()` startet nur den Rebuilder. Registrierung = **Org-Schritt**: `System.schedule('SCRUM-504 LastContact nightly', '0 0 3 * * ?', job)` — CronTrigger-Readback. Zeitfenster 3 Uhr frei (2 Uhr=388, 6 Uhr=OpportunityOverdue belegt). |
| 6 | `SCRUM504_LastContact.permissionset-meta.xml` | `fieldPermissions` **read-only** (`editable=false`) auf alle 4 gelesenen Felder: `Last_Contact_Date__c`, `Last_Contact_Channel__c`, `Last_Contact_By__c`, `Is_Inactive__c`. Kein Profil-Edit. Kein `apexClass`-Eintrag (Haus-Muster 428 — E2E läuft damit; Fallback falls Readback eine Wand zeigt: eine Zeile `apexClassAccess`). **Zuweisung + Readback sind Pflicht-Elemente des Developer-Handoffs** (382/386/388/390/421-Lektion: deployte PS ohne Zuweisung = unsichtbares Feature). |
| 7 | `SCRUM504LastContactController.cls` | `with sharing`. Pre-Check: `Schema.SObjectType.Account.fields.<4 Felder>.getDescribe().isAccessible()` — eines false → `{status:'NO_ACCESS'}` (LWC unterscheidbar von Fehler/leer). Interface unten. |
| 8 | LWC `scr504LastContact` | Target `lightning__RecordPage`, `@api recordId`, apiVersion 67.0 (Haus). Zeilt auf Account; Zustände: **Daten** (Datum, Kanal-Label, „von", + Badge „Handlungsbedarf" wenn needsAttention) / **„Nie kontaktiert"** (AC3, klar von Fehler getrennt) / **Fehler** / **KEIN ZUGRIFF** (NO_ACCESS). |
| 9 | LWC `scr504AttentionList` | Targets `lightning__Tab` + `lightning__AppPage`, apiVersion 67.0. Tabelle: Kunde \| Letzter Kontakt \| Kanal \| Von \| Tage; Zeile → Account-Record; Empty-State „Keine Kunden mit Handlungsbedarf". Sortierung kommt serverseitig aus dem Controller (Apex), kein Client-Re-Sort. Zugang = Org-Schritt (Placement; Repo trackt keine FlexiPages/LWC-Tabs — Haus-Muster). |

### Controller-Interface

```ts
// SCRUM504LastContactController (with sharing) — je Methode 1 SOQL
getLastContact(accountId: string): {
  status: 'OK' | 'NO_ACCESS' | 'NOT_FOUND',
  neverContacted: boolean,        // Datum == null  → AC3
  needsAttention: boolean,        // never || date < Date.today().addDays(-90) → AC2
  date: string | null,            // ISO
  channel: string | null,         // Call | Email | Meeting (Kanonwert)
  channelLabel: string | null,    // Anruf | E-Mail | Termin (UI-Map, 3 feste Werte)
  byName: string | null
}
getAttentionList(): {
  status: 'OK' | 'NO_ACCESS',
  count: number,
  rows: [{ accountId, name, date, channel, channelLabel, byName, daysSince }]
  // Query: WHERE OwnerId = :UserInfo.getUserId() (AC5) — Is_Inactive__c und die
  // Attention-Regel als IN-MEMORY-Filter, Sortierung in Apex:
  //   AC6: nie-kontaktiert zuerst, dann Datum aufsteigend; Gleichstand: Name aufsteigend (stabil)
}
```

**Attention-Regel (eine Quelle, Konstante `ATTENTION_DAYS = 90`):**
`needsAttention = date == null || date < Date.today().addDays(-90)`.
Grenze: genau 90 Tage her = **kein** Handlungsbedarf („über 90 Tage"), 91 Tage = ja.
Nie-Kontaktierte sind per Definition Handlungsbedarf (AC2/AC6).

## Tests

**Apex (Developer, Test-Org; Test-Klassen sind Test-Artefakte — Haus-Regel):**

1. `SCRUM504LastContactTest` — Handler/Trigger/Batch/Scheduler:
   - AC1: abgeschlossener Call → Datum/Kanal `Call`/von; E-Mail → `Email`; beendeter Termin → `Meeting`
   - AC3: ohne zählende Aktivität → alle 3 Felder null (nie kontaktiert)
   - AC4: offener Task (`Status='Not Started'`) zählt nicht; zukünftiger Termin zählt nicht;
     beendeter Termin zählt; All-Day-Regel (beide EndDateTime-Repräsentationen)
   - AC6-Kür: Gleichstand Termin vs. Call am selben Tag → Termin gewinnt (höherer Id-String)
   - AC9: 1 Account mit 600 Aktivitäten → `recompute()` Limits-Delta ≤ 6 SOQL + ≤ 1 DML;
     Controller-Aufrufe ≤ 1 SOQL je Methode
   - Rebuilder: `runOnce()` setzt korrekte Werte; **2. Lauf = 0 DML-Writes** (Idempotenz);
     `Scheduler.execute()` startet den Batch
   - Trigger-Pfade: Task abgeschlossen → Rollup sofort; Task wieder geöffnet → Rollup fällt
     zurück; Event-Delete/Konto-Wechsel → Rebuild (Superset-Change-Detection)
2. `SCRUM504AttentionListTest` — Controller:
   - AC5: fremder Account (OwnerId ≠ laufender User) nicht in Liste; eigener schon
   - AC7: `Is_Inactive__c=true` nie in Liste
   - AC2-Grenze: 90 Tage = nein, 91 Tage = ja, nie kontaktiert = ja
   - AC6: Sortierung nie-kontaktiert zuerst, dann aufsteigend; `daysSince` korrekt
   - AC8 (runAs-Teil):eingeschränkter User bekommt `{status:'NO_ACCESS'}` — **Fixture-Regel:**
     User/PSA-DML nicht in derselben Transaktion wie Business-DML → eigene Testmethode(n),
     in denen nur Setup läuft (438/442/483-Lektion)
3. `SCRUM504LastContactFlsTest` — Haus-Template 413 (verifiziert gelesen):
   Standard-User ohne PS: `isAccessible()=false` für **alle 4** Felder; PSA; mit PS:
   `isAccessible()=true` **und** `isUpdateable()=false` (read-only-Beweis).
   Trap-Regel (430/470): kein `System.assert(false)` in einem try, dessen catch einen
   Flaggsetter — Negative-Probe über Describe-Flags, nicht über try/catch-SOQL.

**Playwright E2E (Tester, Spec `tests/e2e/SCRUM-504-last-contact.spec.ts`):**
Auth nur über frontdoor.jsp-Exchange in globalSetup/storageState (Login-Seite und rohe
sid-Cookie verboten); kein `networkidle` auf Lightning-Seiten; pro Element genau ein
probingter Locator. Scope:
- (a) Recordpage-Widget zeigt geseiteten Kontakt (Datum/Kanal/von) — Account mit echter Record-ID öffnen (460-Lektion)
- (b) Account ohne Aktivitäten → „Nie kontaktiert" (nicht leer, nicht Fehler) + Badge
- (c) Liste: eigene Kunden, nie-kontaktierte zuerst, dann aufsteigend; inaktiver Kunde fehlt; fremder Kunde fehlt
- (d) **Negative-Access-Test** (Pflicht):eingeschränkter User → Widget/Liste zeigen keine Daten (NO_ACCESS-Zustand)
- (e) Timing: Account mit 500+ Aktivitäten — Page-/Listen-Render < 3 s (Vorschlag, PO bestätigt)
- Seededaten werden vom Tester als Test-Artefakte angelegt und wieder bereinigt.

## AC → Artefakt-Mapping (Review-Checkliste)

| AC | Artefakt | Beweis (Test) |
|----|----------|---------------|
| AC1 | Handler + getLastContact + `scr504LastContact` | LastContactTest AC1-Fälle; E2E (a) |
| AC2 | Controller-Regel + Badge | AttentionListTest Grenze 90/91; E2E (b)/(c) |
| AC3 | null-Semantik + 4-Zustands-LWC | LastContactTest AC3; E2E (b) |
| AC4 | Zählregeln (Status/Endzeit) | LastContactTest AC4-Fälle |
| AC5 | OwnerId-Filter im Controller | AttentionListTest AC5; E2E (c) |
| AC6 | Apex-Sort (nulls first, date asc, Name tie) | LastContactTest Tie-Kür; AttentionListTest Sort; E2E (c) |
| AC7 | Is_Inactive__c-Filter | AttentionListTest AC7; E2E (c) |
| AC8 | with sharing + NO_ACCESS-Pre-Check + FlsTest | FlsTest (4 Felder); AttentionListTest runAs; E2E (d) |
| AC9 | zweistufige Queries + Bound | LastContactTest 600-Aktivitäten/Limits; E2E (e) < 3 s (Vorschlag) |

## ADR

1. **Apex, kein Flow** — Haus-Standard für nicht-triviale Logik (Trigger + Batch + Scheduler +
   Controller); Flows haben in diesem Projekt wiederholt Deploy-/Schema-Validierungsprobleme.
   Keine deklarative Alternative kommt an die Zeit-basierte Event-Eignung +-bound Queries heran.
2. **Rollup-Felder statt Live-Query pro Seitenaufruf** — (a) `Task.Type`-FLS-Wand ist für den
   CLI-User in beiden Orgs bewiesen; für Standard-User nicht beweisbar → Laufzeit-Queries
   berühren nur PS-granted Account-Felder; (b) AC9: Reads sind O(1) unabhängig von der
   Aktivitätsmenge; (c) ein Nachtlauf ist für die zeitbasierte Event-Eignung ohnehin nötig →
   Persistenz ist dessen natürliches Ergebnis; (d) Haus-Präzedenz 413/403.
   Abweichungs-Notiz: 413 persistierte für List-View-Filterbarkeit; 504's Liste ist
   LWC+Apex-sortiert (List Views können AC5+AC6 nicht ausdrücken: kein OR-Filter,
   Sortierung nicht in der Quelle — SCRUM-432 gemessen).
   **„Von" als Text-Snapshot statt Lookup(User):** keine `__r.Name`-Präzedenz im Haus (grep 0),
   User-FLS zur Laufzeit unbewiesen; Snapshot-Semantik passt zur Kontakthistorie.
3. **Attention live im Controller, kein Formula-/Flag-Feld** — Formula-Checkbox-Rückgabetyp
   unbewiesen (Regel: Shapes nicht erfinden; `metadata-shape-oracle` gilt); gespeichertes Flag
   altert an Tagesgrenzen ohne Event; eine Regel-Quelle, an der Grenze getestet.
4. **Event „abgeschlossen" = Ende in der Vergangenheit** (`EndDateTime <= :now` gebunden im
   SOQL; `EndDateTime = null && ActivityDate <= TODAY` = All-Day zählt ab seinem Tag).
   Trigger liefert Immediate für Task-Abschlüsse und nachträgliche Event-Erfassung; der
   Nachtlauf (3 Uhr) fängt den zeitbasierten Übergang — ohne Batch würde ein terminierter
   Zukunftstermin nie gezählt. Datumsbasis des Rollups = `ActivityDate` (413-ADR-2).
5. **Tie-Break:** gleiches ActivityDate → höherer Id-String gewinnt (Beobachtung: Event > Task
   am selben Tag; Id-Ordnung ≠ Erstellreihenfolge, 476-Wording).
6. **Scheduler-Registrierung ist Org-Schritt** (`System.schedule` = Runtime, kein Metadata);
   CronTrigger-Readback im Handoff. Test-Org: Developer; Prod: DevOps im Release-Schritt.
7. **AC8-Interpretation (Design-Bestätigung für PO/Tester):** entitlement = (a) Record-Zugriff
   auf den Account (`with sharing` —eingeschränkter User sieht den Account gar nicht), (b) FLS auf die
   Summary-Felder (NO_ACCESS-Wand + FlsTest). Die Aktivitätsdatensätze selbst werden nirgends
   gerendert — das Rollup ist systemgepflegte Account-Ebene-Data, analog zum Standardfeld
   `LastActivityDate` (aggregiert ebenfalls über alle User-Aktivitäten hinweg). Die PO-Regel
   „nur abgeschlossene Aktivitäten zählen" ist eine Eignungs-, keine Sichtbarkeitsregel;
   AC5 scoped die Liste über Account-Ownership.
8. **FLS/Sharing:** PS read-only für 4 Felder, kein Profil-Edit, kein apexClass (428-Muster;
   Fallback dokumentiert bei #6). Sharing: **kein Impact** — Felder erben Account-Sharing
   (OWD Public Read/Write, 467 gemessen), Controller `with sharing`, keine neuen Sharing Rules. **Role hierarchy: kein Impact** — AC5 filtert direkt auf OwnerId (= UserInfo.getUserId()), keine rollenbasierte Logik (PO-Kommentar 24258: keine neuen Sharing Rules angenommen — bestätigt).
9. **apiVersion:** LWC 67.0 (Haus `customerduplicates`), Apex/Trigger 63.0 (Haus neueste,
   SCRUM497); CI-Lint ist maßgeblich.
10. **Governor-Limits:** zweistufige Queries begrenzen Zeilenvolumen (Aggregat 1 Zeile/Account;
   Details nur Max-Daten); recompute ≤ 6 SOQL + 1 DML; Nachtlauf chunkt 200 Accounts,
   mustWrite → ~0 Writes im Ruhezustand (Datenlage: Befund-Notizen). Restrisiko: pathologische
   Massen-Aktivitäten am selben Tag für viele Accounts desselben Chunks — in dieser Org-Scale
   (325 Accounts, ~0 Activities) akzeptiert; Chunk-Verfeinerung bei Bedarf.

## Org-Schritte (Reihenfolge)

**Test-Org (Developer):**
1. Shapes check-only validieren (3 Felder, `metadata-shape-oracle`), dann deployen
   (Manifest `manifest/scr504-last-contact*.xml`, Felder vor referenzierenden Klassen).
2. Rebuilder `runOnce()` ausführen — Erwartung: ~0 Änderungen (Datenlage Befund-Notizen);
   Ergebnis notieren.
3. Scheduler registrieren (`0 0 3 * * ?`), **CronTrigger-Readback** in den Handoff-Kommentar.
4. PS `SCRUM504_LastContact` zuweisen (CLI-User + menschlicher Test-Account), **Readback**:
   `PermissionSetAssignment`-Liste + ein Feld über eine echte Session gelesen (Haus-Regel).
5. FlexiPage-Org-Schritt: `scr504LastContact` auf Account-Recordpage; LWC-Zugang zur Liste
   (AppPage-Placement oder Tab) — vor Spaltenwechsel nach „Review"→„Testen" fertig, sonst
   kann der Tester (a)–(e) nicht fahren. Placement-Readback (FlexiPage-Query) mitliefern.

**Prod-Org (DevOps, im Release-Schritt):** deployen → PS zuweisen an alle Nutzer, die Accounts sehen dürfen (PO-Vorgabe Kommentar 24258: „Read for every user who can see the account“) + Readback → Rebuilder runOnce → Scheduler 3 Uhr registrieren (CronTrigger-Readback) →
FlexiPage/Placement.

## Offene Entscheidungen

- [ ] **PO:** AC9-Schwellenwerte — Vorschlag: recompute ≤ 6 SOQL + ≤ 1 DML je Aufruf
  (aktivitätsmengen-unabhängig), Controller ≤ 1 SOQL je Methode, E2E-Render < 3 s.
  Das Ticket verlangt „proposed by Architect, confirmed by PO" → PO bestätigt im Ticket.
- [ ] **PO (nicht blockierend):** Verlinkungsregel — Zählen nur Aktivitäten mit
  WhatId=Account (PO-Vorschlag, hier umgesetzt)? Nur-WhoId-Aktivitäten (Kontakt-Ebene)
  bleiben SCRUM-413-Domäne; falls PO sie will: eine WHERE-Klausel im Handler.
- [ ] **Developer:** All-Day-Event-Repräsentation in Test-Org verifizieren (0 Events im Org);
  Befund in `docs/SCRUM-504-notizen.md` ergänzen. Regel ist für beide Repräsentationen korrekt.
- [ ] **Hinweis (kein 504-Blocker):** SCRUM-388/424-PS in Test-Org an niemandem zugewiesen
  (fls-check) — Hygiene-Aufwand für das Board, nicht Teil dieser Story.

## Nicht in Scope

Kein Classic-Layout (Repo trackt keine Account-Layouts; Anzeige = Lightning-LWC),
kein List View (Haus-Limitierung 432; Liste = LWC), keine Profil-Edits, keine neuen
Sharing Rules, kein Kontakt-Ebenen-Rollup (413-Domäne), `Is_Inactive__c` und der 388er
Nachtlauf bleiben unverändert, keine Änderung an `LastActivityDate` (Standardfeld).
