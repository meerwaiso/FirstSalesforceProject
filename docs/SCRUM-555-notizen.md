# SCRUM-555 Notizen (Architect) — gehärtete Befunde, überleben Kompression

Repo-Survey-Basis: origin/master @ ea35171 (fetch 2026-12-23). Org: Test-Org via sf-CLI.

## Org-Fakten (gemessen 2026-12-23)
- Case-Picklists: Type=Mechanical/Electrical/Electronic/Structural/Other (KEIN Beschwerde-Typ);
  Priority=High/Medium/Low; Status=New/Working/Escalated/Closed; Origin=Phone/Email/Web.
- Kundenstatus__c=Standard/Premium; Servicebereich__c=Technik/Vertrag/Rechnung/Allgemein.
- User: 11 Stück, UserRole.Name bei ALLEN null (Rollen-Hierarchie ungenutzt — wie 445/509).
- User.ManagerId: nur 4/11 belegt.
- Account.Industry befüllt (10 Accounts: Electronics, Consulting, Transportation,
  Construction, Energy×3, Apparel×2, Hospitality, Biotechnology, Education).
- Organization-SOQL hat KEINE Sharing-Model-Spalten (AccountSharingModel etc. existieren
  nicht — „No such column"; OWD nicht per SOQL lesbar, wie Memory sagt).
- Es gibt bereits: Case.Offene_High_Cases_Kunde__c (Number, systemgepflegt, SCRUM-420,
  Prädikat: Status≠Closed + Priority=High) — maintained by CaseEscalationKunde.cls.
- DiscountApprovalManager__c existiert: Rep__c(User), Manager__c(User), Region__c,
  Rotation_Seq__c; Pflege-PS SCRUM445_DirectManager_Map.

## Repo-Fakten (Haus-Patterns)
- Freigabe-Flow-Haus: Discount_Request__c + DiscountApprovalEscalationBatch/Scheduler
  (SCRUM-445/509); workingDaysSince (Mo–Fr, DiscountApprovalService:429);
  Notify: FeedItem-Queueable (509) bzw. Messaging.SingleEmailMessage inline (550, kein
  Template-Verzeichnis im Repo).
- Quartals-Key-Pattern: RepQuarterlyTargetKeyTrigger → CommissionConfigKeyHandler
  (Unique_Key Text, weil formula+unique abgelehnt wird — gemessen 2026-12-05).
- Report-Typen: Custom-Object → reportTypes/SCRUMnnn_*.reportType-meta.xml
  (baseObject + sections/columns/<table>; Shape SCRUM483/550). Account-Report →
  reportType AccountList („Account" ist KEIN gültiger Wert — Haus-Kommentar im Repo).
  Report-Feldpfade: Objekt$feld.Pfad (550: Monatsabschluss__c$Account__c.Name);
  groupingsDown FLAT; scope organization.
- Share-Objekt-Suffix: <Object>__Share (509-Notiz; „Discount_Request__Share falsch" —
  vor erster Share-DML describe-verifizieren). Share-Inserts: 509 RB-3 grün
  (allOrNone=false, SYSTEM_MODE), Probe-Pflicht in allen Schreibpfaden (Haus 505:
  DML im FLS-Modus des agierenden Users).
- sharingModel-Enum im Repo nur Private/ReadWrite/ControlledByParent (PublicReadOnly
  abgelehnt — 509-Notiz).
- Account-Layouts: 4 Stück im Repo; 471-Präzedenz: neues Account-Feld in ALLEN vier.
  Delta-Regel 468/469: Branch-Datei = master + nur dieses Ticket.
- apiVersion 67.0 (DiscountApprovalService.cls-meta.xml).
- LWC-Haus: discountApprovalPanel (Approval), CustomerTransferController-Pattern
  (public without sharing + statische @AuraEnabled).
- PS-Namensraum: SCRUMnnn_<Thema>[_Read|_Set|_System|_Teamleitung|_Write].
- fls-gate.py: jedes neue Feld braucht fieldPermissions-Eintrag (required/MD exempt —
  required-Felder: Plattform lehnt fieldPermissions ab, Haus 505a).
- Apex-Gate: scripts/apex-gate.sh --base origin/master --tests <cls> (scoped green ≠ Gate).
- CronTrigger/ScheduledJob in Test-Org NICHT querybar → Evidenz System.schedule +
  AsyncApexJob nach erstem Fire.
- Feiertag__c existiert (Objekt) und wird genutzt von KontingentRecalcJob/
  CaseReminderService/DiscountApprovalService — 509 hat trotzdem Mo–Fr ohne
  Feiertagstabelle gewählt (O-3 dort).

## Entscheidungen (Kurzfassung, Details im Design-Dokument)
- Objekt: Referenzanfrage__c (Private OWD).
- Dringend = Priority High + IsClosed false (ADR-4).
- TL = DiscountApprovalManager__c-Mapping, Fallback ManagerId, dann Requester-Mail (ADR-3).
- Account-OWD unverändert; Liste über without-sharing-Controller (ADR-5).
- PII: Ansprechpartner nur im Set-PS + Controller-Gate (ADR-6, Residuum O-2).
- Zähler = erfasste Gespräche (AC-wörtlich) + G6 Pending-Duplikat-Guard (ADR-7).
- Batches: Eskalation 04:00, Erneuerung 04:30 (Kollisionsprüfung O-3).
