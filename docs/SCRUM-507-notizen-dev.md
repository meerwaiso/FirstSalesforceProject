# SCRUM-507 Notizen (Developer) — Befunde, Werte, Stand

## Auftragslage
- Ticket SCRUM-507, Assignee developer-agent, Status → In Bearbeitung (2026-12-05).
- Worktree: /home/fino/Desktop/SoftwareProjects/Salesforce/wt-scr507
- Branch: feature/SCRUM-507-commission-statement, Basis origin/master @ 6158a0a, Architect-Design-Commit 9e35f49.
- Design: docs/SCRUM-507-design.md (autoritativ), Architect-Notizen: docs/SCRUM-507-notizen.md
- Open Points OP1–OP4: User hat keine Antwort erteilt → Hauptpfad des Designs wird implementiert
  (OP1 = Deal-Feld Commission_Product_Family__c, OP2 = User.ManagerId + Share-Injection,
  OP3 = Neuberechnung bei Draft / Negativzeile bei Approved, OP4 = Scheduler 0 0 4 1 * ? + manuelle Neuberechnung).

## Verbindliche Testdaten (AC2)
Ziel 100.000 · Base 5 % · Above 8 % · 80.000 bereits erreicht · Deal 50.000
→ 20.000 @ 5 % = 1.000 + 30.000 @ 8 % = 2.400 = **3.400**

## Org-Fakten (von Architect gemessen, Test-Org 2026-12-05)
- OpportunityLineItem = 0 Zeilen; Opportunity = 177; Product2 = 26 (Family existiert)
- User WHERE ManagerId != null = 0; Role nicht querybar
- apiVersion Haus-Standard = 63.0
- CRON-Slots belegt: 2 (388), 3 (504), 6 (Overdue) → 4 Uhr frei

## Eigene Befunde
<!-- hier eintragen: jeder Wert aus der Org, jeder Unerwartete-Befehl -->