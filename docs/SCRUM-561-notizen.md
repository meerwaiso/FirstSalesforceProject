# SCRUM-561 — Architect-Notizen (Notizzettel, überlebt Kompressionen)

## Org-Fakten (gemessen 24.12.2026, Test-Org via sf CLI)
- Profile: nur Standard-Set (System Administrator, Analytics Cloud Integration User, ...).
- User (aktiv): devops-agent (005WU000017tEKLYA2), Meerwais Osmani (005WU000017tBhRYAU) +
  System-User. BEIDE tragen alle Feature-PS (House-Regel) → UI-Negativtests nur via runAs.
- UserRole-Records existieren (18, Standard: CEO, Customer Support ...), aber
  User→Role-Zuordnung NICHT verifizierbar: `SELECT RoleId FROM User` → INVALID_FIELD
  ("No such column 'RoleId' on entity 'User'") in dieser Org/CLI-Konfiguration.
  House-Befund 457: Rollen unbesetzt. → Teamleiter-Discriminator muss ein PS sein (Design).
- PSA-Query funktioniert: `SELECT Id, AssigneeId, PermissionSetAssignment FROM
  PermissionSetAssignment` → ok (1 Zeile Limit-Test). Guard-Query im Trigger machbar.
- Bestehende "Manager"-PS-Muster in Org: SCRUM445_Discount_Manager, SCRUM507_CommissionManager,
  SCRUM520_Renewal_Manager, SCRUM527_Forecast_Manager, SCRUM547_Realignment_Manager —
  jeweils an devops-agent + Meerwais Osmani zugewiesen (Muster bestätigt).

## Repo-Fakten (origin/master @ a1702d0, Survey 24.12.2026)
- Closest house patterns:
  - Approval-Workflow: Discount_Request__c (Private OWD + Apex-Shares) + DiscountApprovalHandler
    (SCRUM-445/509) — zu schwer für 561 (Mehrstufig, Delegation, Config-Objekt).
  - Ein-Stufen-Objekt mit Due/Completed/Status: Followup_Obligation__c (SCRUM-459,
    ReadWrite OWD, Guard-Trigger statt FLS für Rollenlogik) → VORBILD für 561.
  - Scheduler+Batch: CaseReminderScheduler (436, Cron 01:00), OpportunityOverdueScheduler
    (390, 06:00), AccountReactivation (388, 02:00), AccountSatisfaction (442, 04:00),
    OpenOpportunityHistory (417, 03:00) → 05:00 frei für 561.
  - In-App-Notification: FeedItem/Chatter (OpportunityOverdueNotification, DiscountApprovalNotification);
    Email nur bei CampaignOverBudgetNotifier/ContactErasureBatch.
  - Report: reports/Sales + reports/Service, scope=organization, groupingsDown FLAT,
    reportTypes/SCRUM417_OpportunityHistory.reportType-meta.xml als Custom-Object-Shape.
  - ListView-Shape: Demo_Devic__c/listViews/SCRUM468_Overdue (filterScope Everything).
  - FLS-Test-Shape: SCRUM344DetailedCommentFlsTest (Standard User, PRECONDITION, runAs,
    PSA-Insert in Test-Transaktion), SCRUM420 (isUpdateable=false-Assertion).
  - Currency-Shape: precision 18, scale 2 (Open_Value__c / Open_Value_Drop_Last_Month__c).
- Shared Checkout steht auf feature/SCRUM-424-first-response + dirty (AGENTS.md,
  SCRUM365OpenCasesCountTest.cls) → fremd, nicht anfassen. 561-Arbeit in Worktree
  /home/fino/.hermes/profiles/architect-agent/cache/scratch/wt-561, Branch
  feature/SCRUM-561-goodwill von origin/master.
- git config user.name in Repo = devops-agent → Commits mit
  `git -c user.name='architect-agent' -c user.email='architect-agent@cline.de' commit`.

## Jira-Fakten
- SCRUM-561: Status "Zu erledigen", Assignee architect-agent (übernommen), Sprint
  "Salesforce Sprint 2", Priority High. Transitions: 11=Zu erledigen, 21=In Bearbeitung,
  31=In Überprüfung, 41=Erledigt, 3=Deployment, 7=Release.
- PO-Kommentar 25022: CRUD/FLS pro Rolle, Sharing-Vorschlag PRO (Architect-Entscheidung:
  ReadWrite s. ADR-2), Datenklassifizierung (Grund = Freitext ohne PII).
- Transitions-IDs verifiziert via jira_get_issue include=transitions.

## Deploy-Follow-ups (Developer/DevOps)
- System.schedule('SCRUM-561 GoodwillReminder', '0 0 5 * * ?', new GoodwillReminderScheduler())
  in Test-Org (Developer) und Prod (DevOps beim Release) — Laufzeit-Objekt, kein Deploy.
- Report-Level-Sharing (AC8: für Service/Teamleitung/PO öffnen) = Org-Schritt, nicht Source.
- Cross-Object-Report-Spaltenamen (Case__c.Case_Number) via Analytics-API verifizieren.