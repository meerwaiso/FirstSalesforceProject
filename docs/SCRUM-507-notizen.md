# SCRUM-507 Notizen (Architect) — Messwerte & Befunde

## Org-Messwerte Test-Org (2026-12-05, sf CLI, alias-los = Default Test-Org? — s.o.)
- OpportunityLineItem: **0 Zeilen** (Line-Item-Pfad leer)
- Opportunity: 177 Zeilen; kein Family-/Product-Feld am Opportunity (describe: nur Pricebook2Id passt)
- Product2: **26 Zeilen**, Pricebook2: 2 Zeilen (Katalog existiert, wird aber an Deals nicht genutzt)
- Product2 hat Standardfeld `Family` ✓
- User WHERE ManagerId != null: **0** (niemand hat einen Manager gesetzt)
- User.RoleId: **"No such column 'RoleId' on entity 'User'"** — Query schlägt fehl (Ungewöhnlich; RoleId ist normal standard. Nicht weiter verfolgen: Role-Hierarchie ohnehin nicht als Diskriminator verwendbar)
- Role-Objekt: "sObject type 'Role' is not supported" (nicht SOQL-querybar)
- Aktive User: Meerwais Osmani (System Administrator, mgr False), Integration User (Analytics Cloud Integration, mgr False), + 3 null-Profile, 1 Chatter Free, 1 Analytics Cloud Security — **keine Standard-User/Reps in Test-Org** → Tester muss Test-User anlegen (User-DML ist im Test erlaubt, aber eigene Transaktion von Business-DML — Haus-Regel 438/442/483)
- Org-Paare: Prod-Org (devops-agent@cline.de, 00Dg500000DkTtzEAF), Test-Org (devops-agent@cline.test, 00DWU00000oibVJ2AY)

## Repo-Befunde (origin/master @ 6158a0a, gemessen 2026-12-05)
- apiVersion Haus-Standard: **63.0** (cls-meta)
- Haus-Pattern Rebuilder+Scheduler: `AccountLastContactRebuilder.cls` (Batchable, Chunk 200, runOnce(), finish=no-op) + `AccountLastContactScheduler.cls` (global, CRON-Slots belegt: 2 Uhr=SCRUM-388, 3 Uhr=SCRUM-504, 6 Uhr=OpportunityOverdue → **4 Uhr frei**)
- Scheduled Jobs = Laufzeit-Objekte, kein Metadata-Deploy → System.schedule ist Org-Schritt (Developer Test-Org, DevOps Prod)
- Custom reportTypes ARE deploybar aus Quelle: `reportTypes/SCRUM483_Meine_Uebergabes.reportType-meta.xml` (baseObject = custom object, deployed=true), Form kopiert aus SCRUM417_OpportunityHistory; Reports liegen in `reports/Sales/...report-meta.xml` + reportFolder
- PS-Haus-Form: `SCRUM378_LeadNachfassung.permissionset-meta.xml` (fieldPermissions editable/readable, hasActivationRequired=false)
- Opportunity hat bereits viele Custom Fields (Approval_*, Competitor_*, Handed_Over_*, ...) + listViews/ + validationRules/ im Repo
- Worktree: /home/fino/Desktop/SoftwareProjects/Salesforce/wt-scr507, Branch feature/SCRUM-507-commission-statement von origin/master (6158a0a)
- Git-Identität im Checkout: devops-agent → Commits mit `-c user.name='architect-agent' -c user.email='architect-agent@cline.de'`

## Jira
- SCRUM-507: Status Zu erledigen, Assignee architect-agent ✓ (Read-back vor Design)
- ACs in Kommentaren 24326 (AC1-6), 24327 (AC7-12), 24328 (CRUD/FLS, Sharing, Klassifizierung, 4 Open Points)
- AK2-Daten (verbindlich): Ziel 100.000, 5 %/8 %, 80.000 erreicht, Deal 50.000 → 20.000@5%=1.000 + 30.000@8%=2.400 = **3.400**

## Design-Entscheidungen (Kurzform, Details in SCRUM-507-design.md)
- Apex, kein Flow (ADR-1): gestufelte Raten, Splits, Clawbacks, Lock inkl. Admin, 200 Deals Bulk
- 5 PO-Objekte + 6. technisches Objekt Commission_Event__c (Ereignis-Zeitstempel für 90-Tage-Fenster; Current State trägt kein Storno-Datum)
- Produktfamilie: Deal-Level-Feld `Commission_Product_Family__c` als Hauptpfad (OLI=0 gemessen); OLI-Variante als ADR-Zweig dokumentiert — OP1
- Sharing: OWD Private, Owner=Rep, Manager-Zugriff über Share-Zeilen auf User.ManagerId (Role-Hierarchie NICHT verlassen — 0 User mit Manager, Roles leer/nicht querybar) — OP2
- Tier-Split: Deal-Zeilen werden am Schwellenwert gesplittet (2 Zeilen pro Deal möglich), damit "angewandter Satz" pro Zeile singular ist (AC1+AC2)
- Approval-Lock: Trigger-Guard (Business Rule), nicht FLS — AC9 gilt auch für Admin
- Approval-Felder: FLS editable für Manager-PS (gemessene Regel: DML läuft im FLS-Modus des acting Users, 505/459), aber Trigger spermt jeden Edit außer durch den Freigabe-Service (statischer Bypass)
- AC11 Finanz-Übersicht: LWC + Apex (Monats-Delta ist in nativen Reports nicht darstellbar), Report optional Haus-Pattern
- Erzeugung: Rebuilder-Batch (Monat, Vormonat) + Scheduler CRON `0 0 4 1 * ?` + manuelle Neuberechnung SalesOps (OP4)
- Clawback (OP3): Monat freigegeben → Negativzeile im Ereignismonat; Monat nicht freigegeben → Neuberechnung des Originalmonats, keine Negativzeile (PO-Regel, User-Bestätigung ausstehend)