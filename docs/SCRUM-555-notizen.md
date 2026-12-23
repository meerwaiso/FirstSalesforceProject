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

---

# SCRUM-555 Notizen (Developer) — ab hier Developer-Abschnitt, überlebt Kompression

## O-3 Kollisionsprüfung Scheduler (erledigt 2026-12-23)
- Org hat 12 Scheduled Jobs (AsyncApexJob JobType='ScheduledApex', alle Queued; CronTrigger in Test-Org nicht querybar — Haus-Befund bestätigt).
- 04:00 bereits durch andere Tickets vorgeschlagen: AccountSatisfactionScheduler, KontingentNotifyScheduler, OpportunityRiskScheduler; 04:30: DemoReservationScheduler.
- ENTSCHEIDUNG: Eskalation CRON `0 10 4 * * ?` (04:10), Erneuerung `0 20 4 * * ?` (04:20) — frei, nah am Design-Willen. CRON ist Laufzeit (System.schedule in Test-Org), KEINE Metadata.

## Entscheidungen/Abweichungen Developer
- E2E-Spec = Tester-Arbeit (Haus-Regel: Playwright-Testartefakte beim Tester); Developer liefert ReferenzanfrageTest + SCRUM555FlsTest im selben PR.
- Share-Insert-Pfade proben: after-insert (Owner) und Escalation-Batch (TL), beide Database.insert(shares, false); SYSTEM_MODE fuer Service-Schreibpfade wie Haus 509 RB.
- workingDaysSince/isWeekend: Kopie aus DiscountApprovalService.cls:432ff (Mo–Fr, Zeller) nach ReferenzanfrageService (ADR-9: Copy statt Cross-Ticket-Import, Quelle benannt).
- Deploy-Reihenfolge: Phase 1 Felder+Objekt (NoTestRun-Dryrun, dann Deploy NoTestRun) → Phase 2 Apex → Phase 3 PS → Phase 4 Layouts → Phase 5 Reports (Tokens vorher Analytics-API) → Tests separat via sf apex run test (Haus-Memory: Test asserting new PS metadata fails in deploy WITH tests).

## Read-back-Evidenz Test-Org (fortlaufend)
- Phase 1 (Feld+Objekt): deployed; FieldDefinition-Readback: Referenzanfrage__c=11 Felder, Account=13 Felder, Referenzanfrage__Share existiert (EntityDefinition).
- Phase 2 (Apex+LWC): deployed; ApexClass LIKE 'Referenz%' = 8, ApexTrigger AccountReferenzTrigger+ReferenzanfrageTrigger = Active.
- Phase 3 (PS): 4 PS deployed; zugewiesen an devops-agent@cline.test + meerwais.osmani@resourceful-bear-6f1u4j.com; PermissionSetAssignment-Readback = 8/8 Zeilen.
- Phase 4 (Layouts): 4 Account-Layouts deployed (Section "Referenzkunde", 13 Felder).
- Phase 5 (Reports): ReportType + 2 Reports deployed; Retrieve zurueck ins Repo (Haus ADR-7: Org-Version carried, Org hat dateGranularity Day ergaenzt).
- Phase 6 (Tests): ReferenzanfrageTest + SCRUM555FlsTest deployed (NoTestRun); Testlauf via sf apex run test (Ergebnis s.u.).

## BEFUNDE (kompiliert/deployt gemessen 2026-12-23, API 67.0)
- relationshipName in CustomField-Metadata wird beim Deploy IGNORIERT: Org-Hauptung per Describe = Default (Feldname+__r) → Account__r/Opportunity__r/Decision_By__r. SOQL-Pfade muessen diese Namen nutzen.
- Test.setCurrentDate(Date) UND Test.setCurrentDateTime(Datetime) existieren in API 67 NICHT (Compiler + anon-Probe). Haus-Weg: Test.setCreatedDate(Id, Datetime) (SCRUM509DiscountApprovalTest Z.713).
- Case.IsClosed ist in DML nicht schreibbar (systemverwaltet) — Status='Closed' genuegt.
- Apex-SOQL: COUNT() ohne Alias/Spaltenname bricht den Parser (COUNT() c → "Unexpected token"); Haus-form: COUNT(Id) caseCount.
- Apex hat KEINEN List-Comparator: Comparable nicht parametrisierbar (API 67), List.sort() nur natuerlich → Insertion-Sort im Controller.
- Anonyme Klassen (new X(){...}) sehen KEINE lokalen Variablen der umgebenden Methode (keine Closures) → Flag-Aufrufe direkt statt Runnable-Wrapper.
- PS-Description ≤ 255 Zeichen (Deploy lehnt laenger ab); modifyAllRecords=true erfordert allowDelete=true.
- ListView-Spalten auf Custom-Object: bare API-Namen (Objekt.faeld wird doppelt_gelöst: "Referenzanfrage__c.Referenzanfrage__c..."); Standard-Spalte = NAME-Token (CreatedDate als Spalte abgelehnt).
- TextArea nimmt KEIN <length> in Metadata (Design-Wunsch 320 nicht umsetzbar → Default-TextArea).
- Required-Lookup braucht <deleteConstraint>Restrict|Cascade</deleteConstraint>.
- Layout-Manifest-Members = DATEINAMEN-Form mit %28 (%28Sales%29), nicht "(Sales)".
- sf project retrieve: Flag ist --output-dir (nicht --outputdir) und muss INS Projekt zeigen.
- sf org assign permset: -b/--on-behalf-of fuer Usernames (nicht -u); -n nimmt mehrere PS, -b mehrere User.
- sf apex run: Code kommt per -f &lt;datei&gt;, kein Inline-Flag.
- Standard-Profil (Test-Org) hat 0 FieldPermissions-Zeilen → Negativ-FLS-Tests ohne PS erfuellbar (gemessen 2026-12-23).
- Deploy-Reihenfolge hat funktioniert: Felder → Apex → PS → Layouts → Reports → Tests (je NoTestRun-Dryrun vorher, je separater Commit).

## FINAL-EVIDENZ (2026-12-23, Handoff-bereit)
- **apex-gate GREEN** (validate + in-sync + run): `scripts/apex-gate.sh --base origin/master --tests ReferenzanfrageTest,SCRUM555FlsTest` — 33/33 Tests, Outcome Passed.
- **Coverage** (sf apex run test --code-coverage): ReferenzAnfrageController 88%, ReferenzanfrageHandler 97%, ReferenzanfrageService 99%, ReferenzanfrageNotify/Batches/Scheduler/Trigger 95-100% — alle >= 85%.
- **fls-check.sh Account Referenzart__c**: URTEIL "Sichtbar fuer devops-agent@cline.test"; Zuweisung 4 PS x 2 Benutzer (devops-agent@cline.test, meerwais.osmani@resourceful-bear-6f1u4j.com) = 8 PermissionSetAssignment-Zeilen.
- **Scheduler**: System.schedule ohne Exception ausgefuehrt fuer "SCRUM-555 Referenz-Eskalation (04:10)" (CRON 0 10 4 * * ?) und "SCRUM-555 Referenz-Erneuerung (04:20)" (0 20 4 * * ?). Evidenzgrenze: CronTrigger UND ScheduledApex in dieser Org nicht querybar (REST, Tooling UND anon Apex — House-Befund bestaetigt und erweitert). Vor-Schedule-Messung: 0 sichtbare Jobs (keine Kollision).
- **relationshipName FINAL**: Element im Metadata PFLICHT (Validate: "Must specify: relationshipName"), WERT wird vom Deploy IGNORIERT — Haus-Messung: Handover_Acct_From -> Org Handed_Over_From__r; Cases_Drittparty_Fabrikant -> Org Drittparty_Fabrikant__r; Phase 1: Referenzanfragen -> Org Account__r. Org-Pfade = Default (Account__r/Opportunity__r/Decision_By__r). ACHTUNG Release: Prod-Verhalten bei Erst-Anlage nicht messbar (nie deployt) — Drift-Gate/release-deploy.py ist das Netz; falls Prod den Wert anwendet, sind die zwei Controller-SOQL-Pfade anzupassen.
- **Controller-Messbefunde** (Probe555Share/ProbeWS, inzwischen geloescht): (1) Apex-SOQL ENFORCELT FLS im User-Kontext — "No such column" fuer Felder ohne FLS-Read (widerspricht Design-ADR-6-Aussage "Apex-SOQL erzwingt keine FLS" — Architect-Korrekturnoetig). (2) without-sharing-SOQL liefert "List has no rows" fuer User OHNE Record-Zugriff (OWD Private, keine Share) — getContactData faengt QueryException jetzt polite ab (Existenz wird nicht geleakt).
- **Weitere API-67-Befunde**: Test.setCurrentDate/setCurrentDateTime existieren NICHT — Haus-Weg ist Test.setCreatedDate(Id, Datetime) (SCRUM509DiscountApprovalTest Z.713). Case.IsClosed nicht schreibbar (systemverwaltet); geschlossener Case verlangt Customer_Satisfaction__c (ValRule SCRUM-442). User-Alias max 8 Zeichen. MIXED_DML: Setup- und Non-Setup-DML nicht in EINER Testmethoden-Transaktion (Reihenfolge egal — Probe-Messung). Nach Request-Insert existieren 2 Share-Zeilen: Manual (Handler) + Owner/All (Plattform-Automatik fuer den Requester).
- **Design-Abweichung (dokumentiert im Handler)**: Share an Kontoinhaber = Edit statt Read — ohne Edit-Share kann der Owner nicht per UI entscheiden.
- **Probe-Klassen** (Probe555Share/ProbeWS/ProbeWSShared) nach gruener Messung aus Repo UND Org entfernt (Haus-Regel). Probe547* gehort SCRUM-547 — unangetastet.
