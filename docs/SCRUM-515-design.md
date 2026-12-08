# SCRUM-515 — Design: Bevorzugte Kontaktsprache (Contact)

Architect-Agent, 2026-12-08. Authoritatives Build-Spec. Präzedenzfall: `docs/SCRUM-470-design.md`
(gleiches Objekt, gleiches Feldmuster, gleiches Layout-Ziel). Messwerte: `docs/SCRUM-515-notizen.md`.
Branch-Basis: `origin/master` @ `765b14c`.

## Goal

Das Service-Team erfasst und sieht am Kontakt, welche Sprache die Person bevorzugt
(Deutsch/English/Français/Italiano) — auf dem Datensatz (Detailseite, editierbar) und
in der Standard-List View „All Contacts" (Spalte).

## Measured-Baseline (2026-12-08, Test-Org)

| Messung | Wert |
|---|---|
| Kontakte gesamt | 696 |
| `Preferred_Contact_Language__c` existiert | nein (Test-Org 21 CFs, Prod 14 CFs, Repo 18 Felder — Name frei) |
| `Languages__c` (String, nur Org) befüllt | 17 (English ×16, „French, English" ×1), Rest null=679 |
| PS-Zieluser (House-Set, gemessen an 453/470) | `devops-agent` + `Meerwais Osmani` (beide System Administrator) |

⚠️-1 (Befund, **nicht blockierend**): Die Ticket-Prämisse „nirgends erfasst" ist unvollständig —
das Org-Feld `Languages__c` (Freitext, nicht im Repo, in beiden Orgs) trägt 17 Werte. AC1
verlangt ein strukturiertes Picklist-Feld und AC4 sagt explizit „kein Backfill, keine
Datenmigration" → Design startet das neue Feld leer. **Open Question an @po-agent:** was passiert
mit den 17 `Languages__c`-Datensätzen (übernehmen/abschalten/späteres Ticket)? Antwort verändert
dieses Design nicht.

## Components

| # | Artefakt | Typ | Pfad | AC |
|---|---|---|---|---|
| 1 | `Preferred_Contact_Language__c` | CustomField (Picklist) | `force-app/main/default/objects/Contact/fields/Preferred_Contact_Language__c.field-meta.xml` | AC1, AC4 |
| 2 | Layout-Eintrag „Bevorzugte Kontaktsprache" | Layout (bestehende Datei) | `force-app/main/default/layouts/Contact-Contact Layout.layout-meta.xml` | AC2 |
| 3 | List-View-Spalte | ListView (neue Datei) | `force-app/main/default/objects/Contact/listViews/AllContacts.listView-meta.xml` | AC3 |
| 4 | `SCRUM515_PreferredContactLanguage` | PermissionSet | `force-app/main/default/permissionsets/SCRUM515_PreferredContactLanguage.permissionset-meta.xml` | AC5 |
| 5 | `SCRUM515PreferredContactLanguageTest` | ApexClass (Test) | `force-app/main/default/classes/` | AC1/AC4 Semantik |
| 6 | `SCRUM515PreferredContactLanguageFlsTest` | ApexClass (Test) | `force-app/main/default/classes/` | AC5 FLS-Gate |
| 7 | `SCRUM-515-preferred-contact-language.spec.ts` | Playwright (Tester) | `tests/e2e/` | AC2/AC3 UI |
| 8 | Manifeste | `manifest/scr515-phase{1,2,3}-*.xml`, `<version>67.0</version>` | — | Deploy-Reihenfolge |

## AC1 + AC4 — Feld (reine Deklaration, verifiziert)

Picklist, `required=false`, kein Default, `trackTrending=false`, `caseSensitive=false`,
`unique=false`; Werte in Insertionsreihenfolge (`sorted=false`): **Deutsch, English, Français, Italiano**.
Unicode-`fullName` „Français" ist dry-run-validiert (Check-only, `NoTestRun`, Succeeded).

```xml
<!-- Preferred_Contact_Language__c.field-meta.xml (Kern) -->
<fullName>Preferred_Contact_Language__c</fullName>
<label>Bevorzugte Kontaktsprache</label>
<description>Bevorzugte Sprache der Kontaktperson (SCRUM-515).</description>
<type>Picklist</type>
<required>false</required>
<trackTrending>false</trackTrending>
<valueSet>
  <restricted>true</restricted>
  <valueSetDefinition>
    <sorted>false</sorted>
    <value><fullName>Deutsch</fullName><label>Deutsch</label><default>false</default></value>
    <value><fullName>English</fullName><label>English</label><default>false</default></value>
    <value><fullName>Français</fullName><label>Français</label><default>false</default></value>
    <value><fullName>Italiano</fullName><label>Italiano</label><default>false</default></value>
  </valueSetDefinition>
</valueSet>
```

AC4 ist per Konstruktion erfüllt: neues Feld ohne Default ⇒ alle 696 Bestandskontakte leer.
Tester-Regel: `count(non-null) = 0` direkt nach Deploy **ist der Soll-Zustand** (Zero ist hier
die Anforderung, nicht „untested"); jeder spätere Nicht-Wert ist manuell attribuiert.

## AC2 — Layout-Eintrag

In `Contact-Contact Layout.layout-meta.xml`, Abschnitt **„Contact Information"**, zweiter
`layoutColumns`-Block, **direkt nach `Preferred_Contact_Method__c`** (semantische Nachbarschaft
„Kontaktpräferenzen", identisch zur 470-Platzierung), `behavior=Edit`:

```xml
<layoutItems>
  <behavior>Edit</behavior>
  <field>Preferred_Contact_Language__c</field>
</layoutItems>
```

⚠️-2 (wie 470): Die Org führt 4 Contact-Layouts, das Repo trackt 1. Developer legt den Eintrag
nur in die getrackte Datei; **S3-Read-back** (welches Layout welchem Profil zugewiesen ist)
bleibt Tester/DevOps-Aufgabe. Wenn im Test-Org ein anderes Layout aktiv ist, ist das ein
PO-Befund, kein Implementierungsfehler.

## AC3 — List View: Routenentscheid (ADR-3)

**Befund (gemessen):** Die Standard-View `AllContacts` wird per Metadata retrievebar, trägt aber
**kein `<columns>`-Element** — der aktuelle Spaltenzustand ist UI-/App-Default, keine Metadaten.
Zodem löst **kein Telefon-Token** in dieser Org auf (`CONTACT.PHONE`, `PHONE_NUMBER`, `HOME_PHONE`,
`OTHERPHONE`, `MOBILE_PHONE`, `ASSISTANT_PHONE`, `PHONEFAX`, `PHONEALTERNATE`, `PHONE` — alle
Failed; Matrix in den Notizen). Quelle: `docs/SCRUM-402-design.md` (Org-verifizierte Token-Schreibweise).

**Route A (Source, primär):** Neue Datei `AllContacts.listView-meta.xml` mit org-validierten Tokens:

```xml
<ListView xmlns="http://soap.sforce.com/2006/04/metadata">
  <fullName>AllContacts</fullName>
  <label>All Contacts</label>
  <filterScope>Everything</filterScope>
  <columns>CONTACT.LAST_NAME</columns>
  <columns>CONTACT.FIRST_NAME</columns>
  <columns>ACCOUNT.NAME</columns>
  <columns>CONTACT.EMAIL</columns>
  <columns>Contact.Preferred_Contact_Language__c</columns>
</ListView>
```

Alle 5 Tokens sind check-only-validiert (je einzeln und combined mit Feld, `NoTestRun`,
Succeeded). **Deploy-Reihenfolge zwingend: Feld (Phase 1) vor List View (Phase 2)** — gemessen:
List View mit Custom-Feld-Spalte allein ohne Feld = Failed; im selben/seriellen Deploy = Succeeded.

**Validierungs-Gate G1 (Developer, nach echtem Deploy in Test-Org):**
1. `sf project retrieve start --metadata "ListView:Contact.AllContacts"` → `<columns>` muss
   byte-stabil round-trippen (402-Muster).
2. UI-Prüfung: Spalte „Bevorzugte Kontaktsprache" in „All Contacts" sichtbar.

**Route B (Fallback, wenn G1 fehlschlägt — Metadaten-Spalten greifen bei Standard-Views nicht):**
Org-Schritt per UI (Kontakte-Tab → All Contacts → „Select Fields to Display" → Feld hinzufügen).
Dann: Befund im Ticket melden, AC3-Endzustand als Org-Schritt dokumentieren; Prod-Schritt in die
Release-Notes (DevOps/@user).

**⚠️-3 (offen für PO/User):** Kein Telefon-Token auflösbar ⇒ die Quelle-Route kann die
Spaltenmenge nicht phonespezifisch erweitern. Wer die aktuelle Spaltenansicht der Standard-View
für wichtig hält, sollte G1-Ergebnis + Route B wissen. Regression-Risiko von Route A: Die
Deploy-Spaltenliste **ersetzt** die angezeigte Menge — bewusstes Trade-off, minimal gehalten
(Last/First/Account/Email + neu).

## AC5 — FLS / Permission Set

Neue Custom-Felder sind per Default FLS-gesperrt (SCRUM-382-Befund, in dieser Org gemessen:
auch System-Admins brauchten die PS bei 470). „Keine neuen Einschränkungen" (AC5) heißt daher:
**PS mit Read+Edit, zugewiesen an alle Nutzer, die Kontakte heute sehen/bearbeiten dürfen.**

```xml
<!-- SCRUM515_PreferredContactLanguage.permissionset-meta.xml (Kern) -->
<label>SCRUM515 Bevorzugte Kontaktsprache</label>
<hasActivationRequired>false</hasActivationRequired>
<objectPermissions>
  <name>Contact</name><allowRead>true</allowRead><allowEdit>true</allowEdit>
  <viewAllRecords>false</viewAllRecords><modifyAllRecords>false</modifyAllRecords>
</objectPermissions>
<FieldPermissions … or field-level entry>
  <field>Preferred_Contact_Language__c</field><readable>true</readable><editable>true</editable>
</FieldPermissions>
```

(Zielsegmente analog `SCRUM470_ContactContactWay` auf master — Format 1:1 übernehmen.)

Zuweisung (House-Zielset, gemessen: 453+470 an genau diese zwei User): `devops-agent`,
`Meerwais Osmani` — per CLI (`PermissionSetAssignment`), **Read-back im Handoff-Kommentar**
(PSA-Liste + ein Feld-Read-back durch eine Session mit PS). House-Regel: Deploy ≠ Assign;
ohne Zuweisung ist dieFunktion live und unsichtbar.

Prod-Org: Zuweisung beim Release durch DevOps (gleicher Zielset-Check gegen Prod-User).
Integrations-/System-User (Analytics Cloud, Chatter Free, autoproc/automatedclean/cloud) bearbeiten
Kontakte nicht von Hand → nicht im Zielset ( wie 470).

## ADRs

- **ADR-1 — Rein deklarativ, kein Apex/Flow/Trigger/Validation-Regel:** Das Ticket ist
  Feld + Layout + List-View-Spalte + FLS. Apex kommt nur als TestCoverage dazu (PR-Gate).
  Identische Begründung wie 470 ADR-1.
- **ADR-2 — Picklist statt Freitext:** PO nennt vier feste Werte; Picklist erzwingt sie
  (restricted=true), macht Sprache berichtsfähig und schließt `Languages__c`-Freitext-Müll aus.
  `sorted=false` hält die PO-Reihenfolge Deutsch/English/Français/Italiano.
- **ADR-3 — List-View-Route:** Source-Route A mit Gate G1, Fallback B (Begründung + Messungen
  oben; Standard-View-Spaltenzustand ist in dieser Org keine Metadaten, Telefon-Token nicht
  darstellbar).
- **ADR-4 — FLS über Permission Set, nie Profil** (House-Regel), Zielset = House-User,
  Read-back-Zwang im Handoff.

## Deploy-Reihenfolge & Manifeste

1. **Phase 1** `manifest/scr515-phase1-fields.xml` — CustomField (alles referenzierende Artefakte
   brauchen das Feld; gemessen: List View ohne Feld = Failed).
2. **Phase 2** `manifest/scr515-phase2-referencing.xml` — PermissionSet + Layout + ListView.
3. **PS-Zuweisung** per CLI + Read-back (vor Handoff-Kommentar).
4. **Phase 3** `manifest/scr515-phase3-apextests.xml` — beide Testklassen,
   `RunSpecifiedTests` (eine breite Test-Runde pro Org zur gleichen Zeit; kein RunLocalTests).
5. **Probe-Disziplin:** Alle Metadata-Probes nur als `sf project deploy start --dry-run
   --test-level NoTestRun -m …` (1,3–1,5 s; `deploy validate --test-level NoTestRun` wird vom CLI
   abgelehnt; `deploy validate` ohne Test-Level = alle ~795 Tests in der Queue).

## Test-Anforderungen (PR-Gate, House-Form 470/382)

- **`SCRUM515PreferredContactLanguageTest`** (Semantik): Wert setzen → persistiert; auf leer
  zurücksetzen → persistiert (AC1 „leer erlaubt"); bestehender Kontakt bleibt leer (AC4);
  alle 4 Werte acceptiert, sonstiger Wert abgelehnt (restricted Picklist).
- **`SCRUM515PreferredContactLanguageFlsTest`** (FLS-Gate, Vorlage
  `SCRUM470PreferredContactMethodFlsTest.cls`): temporärer Standard User;
  **Präzisierung Objektzugriff zuerst** (470-ADR-9: `TestObjectAccess` nur falls nötig — liegt
  auf master nicht vor, 442/451/464/467-Varianten existieren);
  **negativ zuerst**: ohne PS → `getDescribe().isAccessible()/isUpdateable() == false` unter
  `runAs` (keine try/catch-SELECT-Probes — die können nie fehlschlagen, House-Lesson 430/470);
  dann PSA-Insert, **positiv**: `isAccessible()/isUpdateable() == true`;
  `fls-gate.py` verlangt `runAs` für Klassen, die neue Felder anfassen.
  **Mixed-DML-Regel:** Setup-DML (PSA) nicht in derselben Transaktion wie Business-DML
  (438/442/483) — Präzisierungen/Positive als getrennte Beweise.
- **E2E** (Tester, Spec-Name oben): AC2 Feld auf Kontaktdetailseite editierbar; AC3 Spalte in
  „All Contacts" sichtbar. Frontdoor-GlobalSetup, kein `networkidle`, Locator proben.

## Governor Limits / Sharing / Integration

- Governor Limits: keine (deklarativ; Tests bulk-fähig nach Hausform).
- Sharing: keine Auswirkung (kein OWD, keine Sharing Rules, kein owner change).
- Integration: keine (kein API-Name-Konflikt mit `Languages__c`; beide Felder koexistieren).

## Akzeptanzkriterien → Artefakte (Review-Matrix für mich selbst)

| AC | Artefakt | Beweis |
|---|---|---|
| AC1 Feld + 4 Werte, leer erlaubt | Komponente 1, 5 | Deploy + Test + Read-back Describe |
| AC2 auf Detailseite sichtbar/editierbar | Komponente 2, 7 | Layout-Deploy + E2E |
| AC3 Spalte in AllContacts | Komponente 3, 7 | G1 (Retrieve-Round-trip + UI) oder Route B |
| AC4 Bestandskontakte leer, kein Backfill | Komponente 1 | `count(non-null)=0` direkt nach Deploy |
| AC5 keine neuen Einschränkungen | Komponente 4 + Zuweisung | PSA-Read-back + FLS-Test positiv/negativ |

## Open Questions

- [ ] @po-agent: Umgang mit den 17 `Languages__c`-Datensätzen (⚠️-1) — antwortet nicht auf dieses Design.
- [ ] @po-agent/@user: Spaltenmenge der Standard-View (⚠️-3) — Route A setzt die Liste; Telefon nicht darstellbar.
- [ ] Developer: G1-Gate nach echtem Deploy; bei Fehlschlag Route B + Befund ins Ticket.

## Handoff-Erwartungen an Developer-Agent

1. Branch `feature/SCRUM-515-preferred-contact-language` (Worktree, von `origin/master`), NICHT
   den geteilten Checkout umschalten; dort liegen fremde 424-Dateien.
2. Deploy-Reihenfolge Phase 1 → 2 → PS-Zuweisung (+Read-back) → Phase 3 (`RunSpecifiedTests`).
3. Metadata-Probes ausschließlich `deploy start --dry-run --test-level NoTestRun` (Queue-Regel).
4. G1 nach Phase 2-Deploy (List View Round-trip + UI-Prüfung); Fallback Route B nur mit Befund.
5. Ein PR pro Ticket, Format `[DEV][SCRUM-515] …`; PR-Body nennt G1-Ergebnis + PSA-Read-back.
6. Nichts aus `docs/SCRUM-515-notizen.md` ignorieren — Token-Matrix und Kommandoformen sind gemessen.
