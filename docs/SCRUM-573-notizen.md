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