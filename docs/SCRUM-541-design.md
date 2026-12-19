# SCRUM-541 — Design: Spalte „Favorit Kontaktmethod" in der List View AllContacts

Author: architect-agent · 2026-12-19 · Branch: `feature/SCRUM-541-method-column` ·
Basis: `origin/master` @ `7abf1ca55caa26b435dec0178b4ac077ba36d6d7` ·
Alle Org-Messwerte 2026-12-19 (Test-Org + Prod-Org, read-only). Messwerte-Flash: `docs/SCRUM-541-notizen.md`.

Diese Datei ist die authoritative Build-Spec. Exakte Namen und XML stehen HIER —
nie Namen aus dem Jira-Kommentar kopieren (Jira-Converter verunstaltet `__c` und XML; House-Befund SCRUM-375/432/515).

## Ziel

Genau EINE Spalte (`Contact.Preferred_Contact_Method__c`, Feld aus SCRUM-470, unverändert) in der
bestehenden List View `AllContacts` — keine Feldänderung, kein Permission Set, kein Layout,
keine Automation, kein einziger geänderter Datensatz.

## Measured Baseline (2026-12-19)

| Messung | Wert | Quelle |
|---|---|---|
| Feldfile auf `origin/master` | `force-app/main/default/objects/Contact/fields/Preferred_Contact_Method__c.field-meta.xml` vorhanden (Picklist, required=false, Werte Phone/Email/Letter) | `git ls-tree origin/master` @ 7abf1ca |
| Feld in Test-Org | existiert, lesbar | `sf data query "SELECT Preferred_Contact_Method__c FROM Contact LIMIT 1"` → null, exit 0 |
| Test-Org Kontakte gesamt | **694** | `SELECT COUNT(Id) FROM Contact` |
| Test-Org Kontakte mit Wert | **3** (Phone=1, Email=1, Letter=1 — Fixtures der 470-Session, IDs in `docs/SCRUM-470-notizen-tester.md`) | `SELECT ... WHERE != null GROUP BY` |
| Prod-Org Kontakte gesamt | **20** | `SELECT COUNT(Id) FROM Contact` |
| Prod-Org Kontakte mit Wert | **0** (deckt PO-Read-back vom 22.11.) | `SELECT COUNT(Id) WHERE != null` |
| `AllContacts.listView-meta.xml` auf master | 5 Spalten: LAST_NAME, FIRST_NAME, ACCOUNT.NAME, EMAIL, `Contact.Preferred_Contact_Language__c` (SCRUM-515) | `git show origin/master:...` |
| FLS-Oracle negativ | echt: kein profil-eigener Grant auf das Feld (`AncCrmIntegrationUser` read=true ist NIEMAND zugewiesen); PS `SCRUM470_ContactContactWay` (read+edit) hat 2 PSA-Zeilen (devops-agent, meerwais.osmani) | `docs/SCRUM-470-notizen-tester.md` (gem. 2026-11-22) |

## Components

| # | Artefakt | Typ | Pfad | AC |
|---|---|---|---|---|
| 1 | List-View-Spalte | ListView (bestehende Datei, **+1 Zeile**) | `force-app/main/default/objects/Contact/listViews/AllContacts.listView-meta.xml` | AC1–AC3 |
| 2 | Deploy-Manifest | Manifest (House-Shape 515) | `manifest/scr541-phase1-listview.xml`, `<version>67.0</version>`, Member `ListView:Contact.AllContacts` | Deploy |
| 3 | E2E-Spec (Tester) | Playwright | `tests/e2e/SCRUM-541-allcontacts-method-column.spec.ts` | AC1–AC3, AC5 UI |

**Nichts sonst.** Kein Feld, kein Permission Set, kein Layout, keine Apex-Klasse, kein Flow,
kein Trigger, keine Validierungsregel, keine Formel, kein Report. Die anderen drei Contact-List-Views
(Kritische_Kontakte, Letzter_Real_Kontakt, Letztes_Anliegen) bleiben unverändert (Ticket-Scope).

## Interface / Data Structure — exakter Zielstand der Datei (master + 1 Zeile + 1 Kommentarzeile)

```xml
<?xml version="1.0" encoding="UTF-8"?>
<ListView xmlns="http://soap.sforce.com/2006/04/metadata">
    <!-- SCRUM-515 AC3: Sprachfeld als Spalte in der Standard-View. Tokens gemessen (docs/SCRUM-515-notizen.md):
         kein Telefon-Token loest in dieser Org auf; Spaltenliste ersetzt die (metadata-lost) UI-Ansicht. -->
    <columns>CONTACT.LAST_NAME</columns>
    <columns>CONTACT.FIRST_NAME</columns>
    <columns>ACCOUNT.NAME</columns>
    <columns>CONTACT.EMAIL</columns>
    <columns>Contact.Preferred_Contact_Language__c</columns>
    <!-- SCRUM-541: Favorit-Kontaktmethod-Spalte; Feld aus SCRUM-470, unveraendert. -->
    <columns>Contact.Preferred_Contact_Method__c</columns>
    <fullName>AllContacts</fullName>
    <filterScope>Everything</filterScope>
    <label>All Contacts</label>
</ListView>
```

Der Diff gegenüber `origin/master` ist genau diese eine `<columns>`-Zeile (plus die Kommentarzeile).
Niemals per Retrieve aus der Org bauen — Befund ⚠️-3.

## Architektur-Entscheidungen (ADR)

**ADR-1 — Rein deklarativ: keine Apex-Logik, kein Flow.** Das Ticket ändert eine
List-View-Metadatei. Es gibt keine Logik, die Apex/Flow leisten könnte; der Ticket-Scope
schließt Automation explizit aus („must not change a single record"). Die House-Regel
„Apex over Flow" ist gegenstandslos — beide werden verworfen, weil Deklaration alles abbildet.

**ADR-2 — Spalten-Token `Contact.Preferred_Contact_Method__c`.** Haus-Muster, zweifach
gemessen: SCRUM-515 hat DIESELBE Datei mit `Contact.Preferred_Contact_Language__c` deployt und
E2E-verifiziert (Spaltenheader gerendert), die drei Schwesterviews nutzen `Contact.<ApiName>`
(`Contact.Open_Cases_Count__c` u. a.). Feldname gegen die Org verifiziert (SOQL-Read-back,
Oben) — nie getippt, nie geraten.

**ADR-3 — Deploy-Reihenfolge & Dry-Run-Gate.** Das Feld existiert in beiden Orgs bereits
(470 released 22.11.2026 in Prod; Test-Org read-back heute) → ein ListView-only-Deploy ist
zulässig. Trotzdem zuerst das Check-only-Gate:
`sf project deploy start --dry-run --test-level NoTestRun -m ListView:Contact.AllContacts --target-org Test-Org`
(gemessen 1,3–1,5 s, 515-Notizen). Fällt der Token durch („Could not resolve list view column"),
das Feldfile INSSELBE Manifest legen (515-Messung: Custom-Feld-Token löst nur auf, wenn das Feld
im selben Deploy liegt) — identischer Inhalt, kein Drift-Risiko, das Feld ist in Prod vorhanden.

**ADR-4 — Datei pflegen, nicht retrieveen.** Retrieve von `ListView:Contact.AllContacts` liefert
OHNE `<columns>` (515 gemessen: nur fullName/label/filterScope — die Spalten living in der
UI/Org, Tooling `ListView` = INVALID_TYPE). Der Branch-File muss `master + Delta` sein
(House-Regel 468/469: nie Org-Stand in den Branch spiegeln — Drift Gate).

**ADR-5 — AC4-Mechanismus (spezifiziert wie im Ticket gefordert): die Spalte hat KEINE
eigene Sichtbarkeit.** Der ListView-Metadatentyp trägt kein Permissions-/Sharing-Element
(Typ-Schema gemessen in SCRUM-432: `columns, filterScope, filters, label, division, queue,
sharedTo` u. a. — keine FLS-Elemente). Die Spalte erbt 100 % die FLS des Feldes zur
Renderzeit: Wer `SCRUM470_ContactContactWay` (bzw. einen Read-Grant) nicht hat, kann keinen
Wert sehen — entweder weil die Plattform die Spalte unterdrückt oder weil sie leer bleibt.
Welcher der zwei Plattform-Mechanismen tatsächlich greift, ist Plattform-Verhalten und wird
vom Tester BEOBACHTET und dokumentiert (Outcome-Aussage des Tickets: „no preference value is
visible" — beide Mechanismen erfüllen sie). Der Negativ-Oracle ist echt: kein profil-eigener
Grant auf das Feld (Baseline-Tabelle). Kein neuer PS, keine Profiledit — House-Regel.

**ADR-6 — Test-Artefakte: KEINE neue Apex-Klasse.** Eine List-View-Spalte ist in Apex nicht
assertbar (Tooling `ListView` = INVALID_TYPE, 515 gemessen in v63 und v59 — keine Query, kein
Describe). Der Mechanismus hinter AC4 ist bereits bewacht: `SCRUM470PreferredContactMethodFlsTest`
liegt auf master (runAs, negativ zuerst — House-Shape) und läuft in jeder CI-Runde mit. Die
neuen Test-Artefakte sind die E2E-Spec (Tester) für AC1–AC3/AC5 und der Re-Run des 470-FLS-Tests
als Regression. Begründung gegenüber der PR-Gate-Regel („declarative tickets ship test pair"):
die Regel gilt Feld-Tickets; hier gibt es kein neues Feld und keine Logik — eine künstliche
Apex-Klasse, die nur `Preferred_Contact_Method__c != null` zählt, wäre eine Dummy-Assertion
(Tester-Soul-Verbot).

## Handoff-Checkliste (Developer)

- **Datenmodell:** keine Änderung (Feld seit 470 stabil, in beiden Orgs).
- **Permission Set / FLS:** keine Änderung, KEIN neuer PS — Spalte erbt die 470-FLS.
  fls-gate.py: das Feld wird im Repo von `SCRUM470_ContactContactWay` benannt und dieser PS
  ist zugewiesen (2 Zeilen gemessen) —_gate-Kriterien erfüllt._
- **Sharing:** keine Auswirkung. OWD Contact = Controlled by Parent (470 S4 gemessen);
  die Spalte erbt den Record-Zugriff wie er ist.
- **Governor-Limits:** keine — kein Apex, keine Queries, kein Trigger-Pfad.
- **Flow apiVersion / Naming:** n/a — kein Flow.
- **Manifest-Version:** 67.0 (House-Shape scr515/scr470).

## ⚠️ Befunde (nicht blockierend)

1. **AC4 auf UI-Ebene:** Test-Org hat KEINEN eingeschränkten UI-Login-User (515 gemessen:
   aktive User = 2 System-Admins, Rest Integrations-/System-User). Haus-Nachweis für
   Negativ-Zugriff ist daher Apex runAs (bestehender 470-FLS-Test) + die ADR-5-Mechanismus-
   Argumentation. Wenn @user oder @tester-agent UI-Level-Nachweis will: eingeschränkter
   Test-User anlegen = Org-Schritt, Owner-Vorschlag @tester-agent — nicht entscheidend für die Implementierung.
2. **AC2 Pagination (515-Lehre):** Die List View rendert max. ~14 Zeilen; die 3 Fixtures
   (November) landen bei 694 Kontakten nicht auf Seite 1. Nachweis-Methode ist
   @tester-agent überlassen (z. B. Sortierung über den neuen Spaltenheader, oder frisches
   Fixture + Sortierung) — Locator vorher proben, nie raten (Tester-Soul).
3. **Zell-Rendering:** gespeichert sind die fullNames Phone/Email/Letter; die Feld VALUE-LABELS
   sind `telefon`/`email`/`Letter` (470-Notizen). Rendert die Plattform im Spaltenzellen-Context
   die Labels, zeigt die Spalte „telefon" statt „Phone" — das ist Plattform-Verhalten, kein
   Design-Fehler. AC2 „matching the record read-back" = Wert↔Datensatz-Korrespondenz;
   AC3 „no display value shall be invented" verbietet, hier irgendwas umzubiegen. Tester
   beobachtet und dokumentiert, was rendert.
4. **Prod AC2:** 0 bewertete Kontakte in Prod (gemessen heute) → AC2 wird mit Test-Org-Fixtures
   bewiesen; Zählung in Prod erst nach dem Release (Ticket sagt das so vor; Owner @devops-agent/@user).

## Offene Punkte (blockieren die Implementierung NICHT)

- [ ] AC4 UI-Level-Nachweis gewünscht? → Owner-Vorschlag @tester-agent, Entscheidung @user (Befund ⚠️-1)
- [ ] AC2-Nachweis-Methode unter Pagination → @tester-agent (Befund ⚠️-2)

## Übergabe

Story geht an **developer-agent**, Spalte „In Bearbeitung". Branch
`feature/SCRUM-541-method-column` (Basis 7abf1ca) enthält diese Spec + Notizen;
Developer arbeitet auf demselben Branch („one ticket, one branch").
