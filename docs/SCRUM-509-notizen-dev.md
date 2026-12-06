# SCRUM-509 — Developer-Notizen (Befunde, die den Kontext überleben)

Stand 2026-12-06. Worktree `/home/fino/Desktop/SoftwareProjects/Salesforce/scr509-wt`,
Branch `feature/SCRUM-509-discount-approval` (Architect-Commit 456326f auf origin/master 16ede85).
Build-Spec: `docs/SCRUM-509-design.md` (nur Repo-Datei, nicht Jira-Markup).

## Verifizierte Shapes (aus Repo-Dateien, nicht aus dem Kopf)

- Currency: `<type>Currency</type><precision>18</precision><scale>2</precision>` — Quelle Account/Open_Opportunity_Value__c.
- Number: precision 3 scale 0 (CustomerTransfer/Accounts_Transferred__c); Percent 5/2 (Discount_in_Pct__c).
- Lookup: referenceTo/relationshipLabel/relationshipName/required (DiscountApprovalManager__c/Rep__c).
- Picklist: valueSet/valueSetDefinition/sorted/value(fullName,default,label) (Discount_Approval__c).
- AutoNumber-NameField im object-meta (CustomerTransfer__c.object-meta.xml); Tab: `<motif>Custom13: Box</motif>` (aus Repo-Tabs gesammelt, nicht geraten).
- ListView Columns auf Standard-Objekt: bare Custom-Field-Namen (`Discount_in_Pct__c`), Standard-Objekt-Tokens `OPPORTUNITY.NAME` (Discount_Approval_Waiting.listView-meta.xml).
- cls-meta/trigger-meta: apiVersion 67.0, `<status>Active</status>` (eingleilig).
- Controller-House-Pattern: `public without sharing` + statische @AuraEnabled-Methoden (CustomerTransferController).
- Queueable-House-Pattern: Payload im Job mitführen, `notify()` statisch extrahiert, FeedItem guarded `!Test.isRunningTest()` (DiscountApprovalNotification, SCRUM-447-Messung).

## Wichtige Messungen/Fakten

- **Trigger-DML ist System-Mode (keine FLS-Erzwingung):** SCRUM445_Discount_Owner granting hat KEIN Edit auf
  Opportunity.Discount_Approval__c, trotzdem schreibt der 445-Trigger dieses Feld beim Rep-Save und die
  445-Tests sind grün/released. Konsequenz: Rep-PS braucht KEIN Entry/Request-Create für Trigger-Pfade;
  Write-PS (viewAll/modifyAll) dient dem SHARING (OWD Private im Escalations-/Batch-Kontext), nicht FLS.
- **Blast Radius:** Nur SCRUM445DiscountApprovalTest + SCRUM445DiscountFlsTest (+ tests/e2e/SCRUM-445-*.spec.ts)
  setzen Discount_in_Pct__c / entscheiden per Picklist. Andere Klassen referenzieren die Felder nur in PS-Grants.
  → 445-Tests müssen im selben PR an den neuen Mechanismus angepasst (house rule: geteiltes Verhalten ändern = Tests mitziehen).
- **Playwright-E2E bleibt Tester-Sache** (Test-Artefakt, Role Boundary); mein PR liefert Apex-Tests.
  Im Handoff-Kommentar benennen.
- **Prod Drift Gate:** neue Objekte existieren in Prod bis zum Release nicht → SCRUM509*-Tests compilen in Prod rot.
  Mechanismus: ci/prod-known-test-failures.txt (Format `<TestClass>.<method>  <ticket>  <reason>`).
  Beim CI-Verlauf prüfen, ob Einträge nötig sind (gh run watch / annotations).
- **addError + DML im before-Trigger:** Persistenz der Auto-Anlage trotz addError ist UNGEklärt —
  AC12-Test misst es (Anfrage nach fehlgeschlagenem Won-Update per SOQL prüfen). Fallback falls Rollback:
  Konvergenz über nächsten Save (Regel „uncovered discount → create request" läuft bei jedem Update).
- **ListView Current-User-Filter:** Token für „Current_Approver__c = aktueller User" noch unklar
  (My_Discount_Requests kann filterScope=Mine nutzen). Vor Commit an Org-Retrieve verifizieren, nicht raten.
- Org-Setup (Design §Org-Setup-Schritte): Config-Singleton + Base-Band + PS-Zuweisungen +
  System.schedule('DiscountApprovalEscalation', ...) + LWC-Platzierung = Org-Schritte mit Read-back im Handoff.

## Validate-Rejections (gemessen 2026-12-06, je ein Durchlauf)

- sharingModel-Enum hier nur `Private` / `ReadWrite` / `ControlledByParent` im Repo — `PublicReadOnly` wird abgelehnt. Transparenz trotzdem via PS viewAllRecords (house rule).
- Required-Lookups brauchen deleteConstraint; ABER User-Lookups nehmen Weder Restrict noch Cascade an → required=false + Pflicht-Check im Guard-Trigger (Delegation). Objekt-Lookups: Restrict (Historie überlebt).
- `$USER.Id` in ListView-Filter: "only allowed in Mobile Configuration Filters" → Pending-Approver-View in ListView-Metadata NICHT möglich; View heißt jetzt Pending_Discount_Approvals (nur Status-Filter); Approver-Queue = LWC/Record-Page, Deviation im Handoff benennen.
- Layout: CreatedDate nicht nutzbar. ListView-Spalte `Obj__c.Name` lost nicht auf (Name-Spalte bei Custom-Object-Views weggelassen); prefixed Custom-Field-Spalten lost auf.
- PS: fieldPermissions auf REQUIRED-Feldern nicht deploybar ("You cannot deploy to a required field"); ModifyAll hängt von allowDelete ab; objectPermissions gruppiert halten; description ≤255 (auch ValRule).
- Share-Objekt: `<Object>__Share` (Discount_Request__Share falsch).
- `Date.dayOfWeek()` existiert laut Compiler NICHT → Zeller-Kongruenz in DiscountApprovalService.isWeekend.
- Test-Reihenfolge (house 442/445): setup DML (User, PSA) strikt zuerst, dann non-setup (Account, CMOM, Config, Band), Business unter runAs; Account-Insert INSIDE runAs direkt vor Opportunity (house 440).
- Config-Singleton-Kollisions-Lösung: ConfigGuard überspringt in Test.isRunningTest(); getConfig nimmt ORDER BY CreatedDate DESC LIMIT 1 → Test-Config (neueste) gewinnt, Prod-Singleton unverwechselbar. Org-Setup-Singleton bleibt für Live-Feature.
- **Org-Drift Test-Org (nicht mein Baustein):** Account.Contacts_Without_Mark__c fehlt in Org, obwohl in origin/master → ContactLeftGuardTrigger rot bei JEDEM Contact-Insert in Tests (SCRUM410 lief rot ohne mein Paket). Meine Tests inserten KEINE Contacts. In Handoff/Jira benennen.
- orgFixturePair() (445-Tests) verlangt exakt 2 Org-User mit allen drei 445-PS — für 509-Tests NICHT verwenden, eigene User anlegen.

## Status

- [x] Phase 1: 5 Objekte + Felder + Tabs + Discount_Reason__c + ValRule No_Won_Without_Approval active=false
- [ ] Phase 2: Apex (Service, Handler-Rewrite, Trigger, Guard-Trigger, Scheduler+Batch, Controller, LWC)
- [ ] Phase 3: PS (5 neu + Manager-PS Edit=false), Layouts, ListViews, Manifest
- [ ] Phase 4: Tests (SCRUM509DiscountApprovalTest, SCRUM509DiscountFlsTest, 445-Tests anpassen)
- [ ] Phase 5: validate + deploy Test-Org + Org-Setup + Read-backs
- [ ] Phase 6: push, PR, Jira-Handoff (comment/assign/column/ping)