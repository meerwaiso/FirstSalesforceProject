# SCRUM-515 Tester-Notizen

## Org-Read-backs (2026-12-08, gemessen)

- Feld `Contact.Preferred_Contact_Language__c`: existiert, Typ picklist, nillable=true,
  restrictedPicklist=true, genau 4 Werte (Deutsch, English, Français, Italiano),
  keiner default. (`sf sobject describe -s Contact -o Test-Org`) → AC1 erfüllt (Org-Seite).
- `SELECT COUNT() FROM Contact WHERE Preferred_Contact_Language__c != null` → totalSize=0
  → AC4 erfüllt (kein Backfill).
- PS `SCRUM515_PreferredContactLanguage` (Id 0PSWU00000YceGz4AJ) existiert;
  PSA: 2 Zeilen — 005WU000017tBhRYAU (meerwais.osmani), 005WU000017tEKLYA2 (devops-agent@cline.test).
- `scripts/fls-check.sh Contact Preferred_Contact_Language__c Test-Org`:
  read+edit via SCRUM515_PS, CLI-User sichtbar → AC5 Positiv erfüllt.
  Nebbefund ( Developer/Architect schon gemeldet): PS AncCrmIntegrationUser grantet read,
  ist aber NIEMAND zugewiesen → wirkungslos.
- ProfileLayout (Tooling): alle 43 Profile → Layout "Contact Layout" (das getrackte Layout).
  Die 4 Contact-Layouts der Org: nur eines profil-zugewiesen? — E2E zeigt, was der
  Test-User (System Administrator → Contact Layout) wirklich rendert.

## Test-Design

- Spec: `tests/e2e/SCRUM-515-preferred-contact-language.spec.ts`
  - AC2: eigener Fixture-Kontakt (sf-CLI-Seed, Unique-Tag), Details-Tab,
    Label sichtbar, Inline-Edit → Picklist-Combobox (Label.nth(0), NICHT startInlineEdit —
    Picklist rendert button+listbox beide mit aria-label, Helper assertet count===1),
    Option "Deutsch" wählen, Save (polling, nicht isVisible), Reload → Wert persistiert.
    Dropdown-offen: alle 4 Optionen sichtbar (AC1 UI-Anteil).
  - AC3: `/lightning/o/Contact/list?filterName=AllContacts` (filterName = DeveloperName),
    Spaltenheader "Bevorzugte Kontaktsprache" sichtbar — Muster SCRUM-453
    (getByText exact auf Custom-Feld-Spaltenheader). Keine Zeilen-Value-Assertion:
    ListView rendert max. 14 Zeilen, Fixture landet bei 700+ Kontakten nicht auf Seite 1.
  - Cleanup: Fixture-Kontakt in afterAll löschen, COUNT() danach re-messsen.
- Negativ-Zugriff (House-Regel): Apex `SCRUM515PreferredContactLanguageFlsTest`
  (runAs, negativ zuerst) — selbst ausführen, Ergebnis in Coverage-Tabelle.
- Guidance-Dialog: dismissGuidance vor Record-Page-Buttons (Skill 4c).

## Offene Punkte

- CI-Status PR #246: Head 2708002 (erster Spec-Commit) → Checks liefen; Head 35aae25
  (Guidance-Fix) ist der Merge-Kandidat.

## Befunde E2E-Runde 1 (2026-12-08, Run 13:49)

- AC3 PASS: Spaltenheader "Bevorzugte Kontaktsprache" in
  /lightning/o/Contact/list?filterName=AllContacts gerendert → Route A wirkt,
  Route B nicht noetig.
- AC2 FAIL (erstes rounds): Test-Timeout beim Combobox-Klick. URSACHE (Screenshot +
  Diag): Guidance-Dialog "Try the new **Field Service** Setup" (nicht "Salesforce
  Setup" wie in Skill 4c) ging NACH dem Edit-Klick auf und deaktivierte das
  Formular → Combobox aria-disabled=true, Klick wartet 180 s.
  FIX (Commit 35aae25): dismissGuidance mit /Try the new/i + Dismiss-Knopf,
  zweiter Aufruf nach Edit-Klick, expect(combobox).toBeEnabled() als Polling.
- Diag belegt: auf frischem Fixture-Kontakt (003WU00001wSVyDYAW, ohne Account,
  ohne Daten) ist die Combobox nach Edit-Klick ENABLED — das Feld ist nicht
  systemseitig disabled. Diag-Fixture danach per sf data delete entfernt
  (LIKE 'SCRUM515%' → 0).