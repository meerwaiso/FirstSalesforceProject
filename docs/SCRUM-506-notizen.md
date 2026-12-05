# SCRUM-506 Notizen (Architect) — harterkämpfte Befunde

Zweigtabelle für den Architekten; wird am Ticket-Ende mit committet.
Gemessen in Test-Org am 2026-12-05, Repo-Stand `origin/master` @ `2a04ab0`.

## Org-Fakten (nicht neu herleiten)

- `OpportunityContactRole` (Standard-Objekt): Felder Id, OpportunityId, ContactId, Role, IsPrimary + Audit. **Keine Custom-Felder.** (`sf sobject describe -s OpportunityContactRole`)
- Role-Picklist (alle active): Business User, **Decision Maker**, Economic Buyer, **Economic Decision Maker**, Evaluator, Executive Sponsor, Influencer, Technical Buyer, Other.
- OCR-Daten: **genau 1 Satz**, Role="Customer" (nicht mal in der aktiven Picklist — Legacy). **0 OCRs mit Role='Decision Maker'.**
- `IsPrimary` auf OCR = eigenes Standardkonzept (Primärkontakt), NICHT mit Decision Maker vermischen.
- StageName-Picklist-Reihenfolge (describe, = Prozessreihenfolge): Prospecting(0), Qualification(1), Needs Analysis(2), Value Proposition(3), Id. Decision Makers(4), Perception Analysis(5), Proposal/Price Quote(6), **Negotiation/Review(7)**, Closed Won(8), Closed Lost(9). Gate-Logik „ab Start-Stage" = Index-Vergleich in dieser Reihenfolge, Closed ausgeschlossen.
- Opportunity.Amount: **precision=18 scale=2** (gemessen) → Schwellwert-Feld Currency(18,2).
- **104 offene Opportunities** (`SELECT COUNT() FROM Opportunity WHERE IsClosed=false`).
- Profile in Test-Org: nur Standard-Profile (System Administrator, Analytics-Integration, Minimum Access, …). **Keine Rep/Manager/Ops-Profile** → Rollen werden über PS-Grants diskriminiert (Haus 457).
- PSA-Stand 505: Meerwais Osmani hält Read+Write+StageStallLimit; devops-agent (CLI-User) hält Read+Write. Niemand sonst.
- `CronTrigger`/`ScheduledJob` nicht abfragbar (Haus 505) — für 506 ohnehin kein Scheduler nötig (kein Zeitaspekt).

## 505-Haus-Pattern (referenziert, nicht nachgebaut)

- `StageStallLimitTrigger`: Before-Insert/Update Singleton-/Unique-Guard mit **deutschsprachigem addError**; After-Branch → Service-Recompute. Genau diese Form übernimmt 506 für die Konfig-Objekt-Singleton-Guards.
- `OpportunityStallTrigger`: **before update ONLY, reiner In-Memory-Reset** (`o.Is_Stalled__c = false`), 0 SOQL, 0 DML. Rep-Stage-Change schreibt damit OHNE Write-PS — belegter Beweis, dass Before-Context-Zuweisung keine FLS-Edit braucht (436 + 505 shipped).
- Service: `loadLimits()` 1 SOQL nie in Loop; `recomputeScope()` neue sObjects mit Id+nur Flags, Chunking 2000 (Haus 459); `recomputeAll()`/`recomputeForStage()`.
- Read-PS: `editable=false` auf Flags, Description „Apex writes in system mode" — **veraltete 436-Aussage**, korrekt ist die 459-Korrektur (User-Mode für Code-SOQL/-DML). Die PS-Grenze-Assertions im FLS-Test sind davon unabhängig und gültig.
- FLS-Test-Form (`SCRUM505_StalledDealsFlsTest`): `mkUser(tag, psNames)` — Standard User anlegen, PSA zuweisen (Setup-DML zuerst), dann alles in `System.runAs`; Negativ = `getDescribe().isAccessible()/isUpdateable()` + abgelehntes SOQL, nie „refused Apex update".
- Report-Form (`Chancen_Stilllegend`, released): Boolean-Filter `<value>1</value>`, `scope=team` für Opportunity-ReportType **produktiv bewiesen**, groupingsDown mit dateGranularity+sortOrder, timeFrame CREATED_DATE 2000–2099 (CLOSE_DATE wirft offene Deals raus — 449), Spalten OPPORTUNITY_NAME/FULL_NAME/STAGE_NAME/AMOUNT.
- Konfig-Objekt-Form: AutoNumber-NameField, ReadWrite, deutsches Label, SCRUM-Beschreibung; **required Fields können keine fieldPermissions-Einträge bekommen** („You cannot deploy to a required field", 505 gemessen; fls-gate.py exemptet required).
- Test-Klassen-Präfix `SCRUM505_`, Service-/Trigger-Klassen ohne Präfix (Feature-Name).

## CLI-/Prozess-Fallen (diese Session)

- `sf sobject describe` kennt in dieser CLI-Version **`-s`, nicht `--s-object`** (exit 2 „Nonexistent flag"). Hilfe lesen, Aufruf reparieren — kein Methodenswechsel.
- `sf data query` CSV-Ausgabe kann bei GROUP BY irreführend abgeschnitten wirken — bei Zweifeln json/Output-Datei.
- Repo-`git config user.name` = **devops-agent** → Commits IMMER mit `git -c user.name='architect-agent' -c user.email='architect-agent@cline.de'` (force-push denied → kein Amend nach Push möglich).
- Shared Checkout steht auf `feature/SCRUM-424-first-response` mit fremden Modified-Files → Arbeit ausschließlich im Worktree `../wt-scr506`.

## Design-Entscheidungen mit Mess-Bezug (Kurzform; Begründung im Design-Doc)

- Q1 (Wie wird ein Decision Maker identifiziert?): **OCR Role='Decision Maker'** existiert als aktiver Picklist-Wert → bestehender Mechanismus, keine neue Designation. PO-Kommentar 24316 verweist ohnehin auf „Contact and the existing contact/role mechanism".
- Q2 (mind. einer oder einzelner Designierter?): **mindestens einer** — OCR unterstützt viele rollengeschlagene Kontakte; „single designated" bräuchte einen neuen Mechanismus und würde IsPrimary (fremdes Konzept) missbrauchen.
- Gate = Apex-addError im Before-Trigger, **keine Validation Rule** (VR kann die Konfiguration nicht lesen; VR auf Opportunity = Haus-442-Lesse).
- Flag-Pflege: P1 Opportunity-Before-Trigger in-memory (436-belegt, keine FLS); P2 OCR-Trigger → **Queueable (System-Kontext)** damit Reps laut PO-KRUD-Spezifikation READ-ONLY auf den Indikatoren bleiben; P3 Konfig-Trigger (Sales-Ops-Kontext, hält Write-PS); P4 Backfill-Batch (CLI-User, hält Write-PS). **Kein Scheduler** — 506 hat keinen Zeitaspekt (anders als 505).
- P2 verlangt einen **verbindlichen Probe-Test**: runAs(Rep ohne Write-PS) legt DM-OCR an → Flag updated ohne FLS-Fehler (beweist System-Kontext des Queueable in dieser Org). Schlägt der Probe fehl → Eskalation an Architect, NIEMALS heimlich Rep-Edit granten (widerspricht PO-Spez).
