# SCRUM-517 — Developer-Notizen (Arbeitsgedächtnis über Kompressionen hinweg)

Worktree: `/home/fino/Desktop/SoftwareProjects/Salesforce/wt-517`, Branch `feature/SCRUM-517-cleanup-wave`, Basis `origin/master` @ `514cd8d`.

## Arbeitsplan (ADR-0)
- P2/P3/P4 sofort; P1 = nur User-Anleitung (keine Repo-Änderung); P5 blockiert auf DevOps-Prod-Existenzliste (kein `message_agent` in dieser Session → Übergabe via Jira); finale volle CI (5 Checks) erst nach allen Paketen.

## Befunde (jeder harte Befund hier rein, sobald er da ist)

### F1 — FLS-Wahrheits-Qualm für ADR-2/ADR-3 (2026-12-09, Code-Reading)
- Das 517-Design (ADR-2/ADR-3) begründet „unbedingtes UPDATE, Apex-DML ist nicht FLS-gated" mit SCRUM-436.
- NEUERE Haus-Messungen sagen das Gegenteil für DML im User-Kontext:
  - `SCRUM505_StalledDealsTest.cls` Z.48–51: „trigger/service DML runs in USER mode … measured: 'fields being inaccessible on Sobject Opportunity' without [Write-PS]".
  - `SCRUM453_ContactLeft_System` PS-Header: „Apex DML checks FLS even in without sharing classes … the Account write fails with 'Operation failed due to fields being inaccessible'".
  - `DecisionMakerService` (SCRUM-506, gemessen 2026-12-05, Validate `0AfWU00000dhdFl0AI`): „from API 67.0 Apex runs in USER context by default" → explizites `AccessLevel.SYSTEM_MODE` auf JEDEM Query und jedem DML (`Database.query(soql, AccessLevel.SYSTEM_MODE)`, `Database.update(buffer, true, AccessLevel.SYSTEM_MODE)`).
- **Umsetzungentscheidung:** Der User-Kontext-Pfad (`recomputeForStage`, 453-`recompute`) bekommt explizites SYSTEM_MODE auf Query+DML (Haus-506-Pattern, kompiliert + CI-grün belegt). Damit gilt T1/T2 unabhängig davon, welche der beiden FLS-Aussagen stimmt — ist das Design wörtlich richtig, ist SYSTEM_MODE redundant-harmlos; ist die 505/506-Messung richtig, ist es der einzige Weg, Marks für Editoren ohne Write-PS zu aktualisieren.
- Abweichung vom Design-Wortlaut („Flag-Spalten aus SELECT entfernen") wird im Jira-Handoff-Kommentar benannt.

### F2 — Querverbindung 505-Tests ↔ 459 (bereits im Test dokumentiert)
- T3/T8 flippen `IsClosed` → `OpportunityFollowupMonitorTrigger` → `FollowupMonitoringHandler.recalculate` selectet 6 Felder aus 459 UNGUARDED → Fixture-User braucht `SCRUM459_FollowupMonitoring_Read/Write` (ist in `mkOpsUser()` schon). Neue 517-Tests müssen das spiegeln, wenn sie IsClosed anfassen.

### F3 — 453-Test-Form (für P3-Tests relevant)
- `SCRUM453ContactLeftTest.prepareMarker()` gibt Read+Set+System+SCRUM359_NewsletterConsent; `recomputeSoqlCount`-Assert: „one recompute call = 2 aggregate SOQL" (Z.421) — ADR-3 entfernt das Account-Current-Value-SELECT, das war aber NICHT mit gezählt (nur die 2 Aggregate) → Assert bleibt 2? NEIN: Z.161 `recomputeSoqlCount += 2` zählt nur Aggregate; Account-SELECT war nie mitgezählt. Also: Budget-Test unverändert (2), aber der Design-Text sagt „anpassen (ein SOQL weniger)" — da das Account-SELECT nie im Counter war, bleibt der Counter-Assert bei 2. Prüfen beim Testen.
- MIXED_DML: User+PSA-Setup DML strikt zuerst, fachliche DML unter EINEM statischen runAs-Closer (Haus 442/467; CI RunLocalTests erzwingt das).

### F4 — 504 ac4-Muster (für P4)
- `ac4_allDayEvent` (Test Z.151–161): „zählt" = `closerToday()` (Mitternachts-Flake), „zählt nicht" = +2 Tage. Fix: `closerToday().addDays(-1)`.
- `ac6` nutzt bereits das sichere Muster (gestern 23:00).
- Handler-Regel All-Day (Z.81–83): `EndDateTime == null` → `ActivityDate <= today` zählt.

## Stand / Nächste Schritte
- [ ] P2: Service+Trigger patchen, T1-Test, Deploy, Test
- [ ] P3: Handler+Trigger+neuer Scheduler, T2/T3-Tests, Deploy, Test
- [ ] P4: ac4-Fix + countsAllDay-Helper + Unit-Tests, All-Day-Repräsentations-Probe, Deploy, Test
- [ ] P5: Inventory vorbereiten (Prod-Spalte leer, Decision „blocked on DevOps"), Lösch-Mechanismus nur PROBEN (Dry-Run), keine Löschungen ohne Prod-Liste
- [ ] P1: User-Anleitung ins Ticket
- [ ] PR + Jira-Handoff (4 Aktionen) + finale CI
