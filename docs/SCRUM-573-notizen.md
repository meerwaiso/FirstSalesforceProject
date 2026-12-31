# SCRUM-573 Notizen (Architect)

- Survey gegen origin/master @ 6577f18 (SCRUM-571), 2026-12-31.
- House-Patterns bestätigt auf master: Contact-Textfeld `Detailed_Comment__c`
  (Text, length 255, required=false, trackTrending=false); PS `SCRUM344_DetailedComment`
  (fieldPermissions readable+editable, hasActivationRequired=false); FLS-Test
  `SCRUM344DetailedCommentFlsTest` (Standard-User-Profil + runAs + PSA, Describe-Asserts).
- Layout: `Contact-Contact Layout.layout-meta.xml`, Section "Contact Information",
  linke Spalte, Name steht bei ~Zeile 17 — Insert direkt danach.
- Shared-Checkout stand auf feature/SCRUM-424 mit fremden Modifikationen
  (AGENTS.md, SCRUM365OpenCasesCountTest.cls) → Arbeit im Worktree /tmp/wt-573.
- Design: Feld `Pronunciation_Hint__c` Text(80) optional; PS
  `SCRUM573_PronunciationHint`; kein Flow/Apex-Prod-Code; Sharing no impact.
- ⚠️ Repo hat nur Classic-Layouts → Lightning-Placement ist Org-Schritt (devops),
  Tester prüft beide UIs. PS nach Deploy an devops-agent + Meerwais Osmani
  zuweisen und read-backen.

## Developer-Notizen (2026-12-31)

- Worktree: /home/fino/Desktop/SoftwareProjects/Salesforce/wt-573 auf Branch
  feature/SCRUM-573-pronunciation-hint (Architect-Commit 45f4e14).
- Artefakte (alle neu):
  - objects/Contact/fields/Pronunciation_Hint__c.field-meta.xml
  - permissionsets/SCRUM573_PronunciationHint.permissionset-meta.xml
  - layouts/Contact-Contact Layout.layout-meta.xml (Insert nach Name, linke Spalte)
  - classes/SCRUM573PronunciationHintFlsTest.cls + meta (apiVersion 62.0)
- Deploy-Reihenfolge: CustomField FIRST, dann Layout+PS (Haus-Regel).
- Shared Tree enthaelt Fremd-Dateien (SCRUM-424 u.a.) — nur explizite Pfade stagen.

## Tester-Notizen (2026-12-31)

- Ticket uebernommen: Status Testen / tester-agent verifiziert. PR #316, Head 2888d84
  (lokal = origin = HEAD identisch).
- Org-Stand Test-Org gemessen: FieldDefinition Contact.Pronunciation_Hint__c
  existiert (Label "Aussprache-Hinweis", Length 80). fls-check.sh: granted
  read+edit durch SCRUM573_PronunciationHint und Agent_Field_Access;
  PermissionSetAssignment LIKE 'SCRUM573%' = 2 Zeilen (devops-agent@cline.test,
  meerwais.osmani@resourceful-bear-6f1u4j.com).
- Aliase: "Test-Org"/"Prod-Org" (nicht test-org). FieldDefinition hat KEINE
  Spalte IsRequired (INVALID_FIELD).
- Worktree wt-SCRUM-573 detached HEAD 2888d84; node_modules per Symlink vom
  Shared Checkout (package.json identisch); Push via
  `git push origin HEAD:feature/SCRUM-573-pronunciation-hint`.
- Smoke 2/2 passed (22.6s) vor Spec-Start.
- Spec: tests/e2e/SCRUM-573-pronunciation-hint.spec.ts, Fixtures via Apex-Seed
  (delete-first), Helpers tests/e2e/record-page.ts. AC5 negativ = Apex runAs
  (SCRUM573PronunciationHintFlsTest).
- Apex-FLS-Test live bestaetigt: sf apex run test -> AsyncApexJobId
  707WU00001dxN8g, ApexTestResult: 1/1 Pass
  (hint_notAccessibleWithoutPS_accessibleWithPS), Klasse enthaelt
  runAs-negativ + positiv + Round-Trip ('Shi-VAWN' / null).
- Lauf 1 (4/5): TC5 rot — LIST-VIEW-HEADER-ZEILE: role=row resolved, aber
  data-row-key-value="HEADER" ist "hidden" (Height-0-Befund SCRUM-516/541
  bestaetigt). Fix: Datenzeilen tr[data-row-key-value]:not(HEADER) zaehlen.
  Isoliert 1 passed (21s), Commit 51e078c.
- Lauf 2 (4/5): TC4 rot — House-Helper saveInlineEdit racet: Save-Button per
  nicht-pollendem isVisible() nach fill() nichtgerendert -> Fallback
  'Save & New' existiert in dieser Org NICHT (Save + Cancel, SCRUM-506).
  Fix: lokaler saveEditPoll mit expect().toBeVisible({20s}). Isoliert
  1 passed (28.9s), Commit 47b9ed8.
- ListView Tooling-Objekt in dieser Org nicht querybar ("sObject type
  'ListView' is not supported") — Liste ueber /lightning/o/Contact/list
  (Default) getestet, das rendert grid + Datenzeilen.