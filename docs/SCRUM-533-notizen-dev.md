# SCRUM-533 Notizen — Developer (Phase 1)

Branch `feature/SCRUM-533-legacy-retirement`, Basis `3e3ad31` (Parent `8332918` = PR-#262-Squash).
Phase 1 = Repo-only, KEINE Org-Side-Effects (PO 24660). Plan: `docs/SCRUM-533-retirement-plan.md`.

## Repo-Änderungen (dieser Commit-Strang)

**Git-rm (14 Dateien):**
- Klassen + Meta: `MarketingConsentGoLive`, `SCRUM531MarketingConsentGoLiveTest`,
  `SCRUM359NewsletterConsentTest`, `SCRUM359NewsletterConsentFlsTest`
- Felder: `Contact/fields/NewsletterConsent__c`, `Contact/fields/ConsentDate__c`
- VRs: `Contact/validationRules/NewsletterConsent_DatumPflicht`, `…_DatumKeineZukunft`
- PS: `SCRUM359_NewsletterConsent.permissionset-meta.xml`
- E2E: `tests/e2e/SCRUM-359_newsletter-consent.spec.ts` (komplett)

**`SCRUM453ContactLeftTest.cls` aktualisiert (test-only, 10 Ersetzungen):**
- `PAST_CONSENT`-Konstante, Legacy-Fixture-Felder in `newContact`/`seedHistory`,
  Legacy-Felder im `contact()`-SOQL entfernt
- `'SCRUM359_NewsletterConsent'` aus der PS-Zuweisung in `prepareMarker` entfernt
  (nicht mehr nötig — Fixture trägt die Legacy-Felder nicht mehr)
- Survival-Asserts entfernt: AC-1 Fixture-Asserts (2), AC-5-Asserts (2), AC-9
  ConsentDate-Assert (1); Header/AC-Mapping auf Retirement umgeschrieben
- Mark-/Aggregation-Asserts unverändert (Plan §5: "Keep Mark/Aggregation asserts")
- Methodenname `mark_setsDateDefault_consentUntouched` bewusst NICHT umbenannt
  (Tester-Doku/Deckungstabellen referenzieren Namen; Minimal-Diff)

**E2E `SCRUM-453-kontakt-austritt.spec.ts`:** AC-5-Testblock (Zeilen 130–150)
exakt entfernt (Assertion: genau 1 `test(` im Block); Header-Zeile, Section-Kommentar
und Describe-Titel auf Retirement angepasst. Alle Helper bleiben von anderen Tests genutzt.

**Layout `Contact-Contact Layout.layout-meta.xml`:** die zwei `layoutItems`-Blöcke
für `NewsletterConsent__c` und `ConsentDate__c` entfernt; die vier neuen
MarketingConsent-Einträge bleiben. Member-Name für Redeploy: `Contact-Contact Layout`
(Präzedenz `scr531-ui.xml`).

**`manifest/scr531-core.xml`:** die Mitglieder `MarketingConsentGoLive` +
`SCRUM531MarketingConsentGoLiveTest` entfernt — Repo-Konsistenz: die Dateien existieren
nicht mehr, ein Manifest mit toten Mitgliedern würde jeden künftigen Deploy dieses
Manifests brechen. (Die historischen Release-Records `release-offene-faelle-*` und
`scrum359-phase1/2` bleiben laut Plan §3 unangetastet — sie referenzieren die Alt-PS,
aber CI deployt sie nicht.)

**Neu:**
- `manifest/scr533-drop-legacy.xml` — destruktives Manifest, Typ-Reihenfolge
  VR → Felder → PS → Klassen (Plan §5 UI-Reihenfolge)
- `manifest/scr533-layout-redeploy.xml` — Haupt-Deploy-Manifest (Layout)

## Ausführungs-Empfehlung Phase 2 (USER — Deny-Regel '*destructiveChanges*')

Plan §5 Schritt 3 zeigt `--post-destructive-changes` OHNE `--manifest`. SCRUM-529-Lehre:
`--pre-destructive-changes` ohne `--manifest` wurde von der CLI abgelehnt; für post ist
es nie verifiziert (SCRUM-517-P5-Kommentar says explicit unverified). Deshalb: EINE
kombinierte Ausführung, die die offene Frage umgeht und die Reihenfolge korrekt stellt
(Layout aktualisiert, solange die Felder noch existieren — gültig in beiden Org-Zuständen —
danach Löschung):

```
sf project deploy start --target-org Test-Org --test-level NoTestRun \
   --manifest manifest/scr533-layout-redeploy.xml \
   --post-destructive-changes manifest/scr533-drop-legacy.xml
```

Prod später nach demselben Muster (gleiche Manifeste; PS-Löschung entfernt dort die
2 User-Zuweisungen — gewollt, PO-Entscheid M2).

## Residual-Check (gemessen, Phase 1 Ende)

Keine CODE-Referenzen mehr auf `NewsletterConsent__c` / unpräfixtes `ConsentDate__c`
außer: (a) `SCRUM453ContactLeftHandler.cls` — nur AC-9-Kommentar ("never read nor
written", Plan: kein Coupling), (b) historische Manifeste (Behaltensein, Plan §3),
(c) docs/ (historische Tickets). Grep-Pattern mit Negative-Lookbehind für
`MarketingConsentDate__c` (Substring-Falle — der erste Grob-Grep hat übermatcht).

## Verifikation

- 453-Test: Compile + Run via `sf project deploy validate … --test-level RunSpecifiedTests`
  (check-only, Null Org-Side-Effects) — Ergebnis unten eintragen.
- CI auf dem PR: Drift Gate auf dem Lösch-PR expectations-frisch (~35 min, kein Cache —
  Plan §5 CI-Hinweis); Verhalten der übrigen Gates auf Deletions-Änderungen erst am PR beobachtbar.
- Phase 2 (nach User-Löschung): Tester verifiziert den aktualisierten 453-Test + 453-E2E-Spec.

## Offene Fragen

- Post-Destructive ohne Hauptmanifest: nie verifiziert → kombinierter Befehl empfohlen (oben).
- Drift Gate auf einem PR, der Komponenten LÖSCHT: Verhalten erst auf dem PR sichtbar
  (Plan §5: bei Rot Phase 2/3 direkt nach Merge sequenzen).
