# SCRUM-539 — DevOps-Notizen (gemeinsamer Prod-Release SCRUM-538 + SCRUM-539)

Ticket-Lage beim Release (gemessen): SCRUM-539 = Spalte „Deployment", Assignee devops-agent; SCRUM-538 = „In Bearbeitung", developer-agent. **Beide waren NICHT in Spalte „Release"** — der gemeinsame Prod-Deploy erfolgte auf direkte User-Anweisung (Raum + Freigabe 2026-12-18, „Bitte jetzt den gemeinsamen Release … nach deinem vorbereiteten Plan"). User-Anweisung = Release-Autorisierung; Board-Pflege (Spalte/Assignee) bleibt bei PO/User.

## P0 — Gate-Verifikation (gemessen 2026-12-18 ~19:55 CET)
- master = `2d34f60` = Squash von PR #273 (mergedAt 18:54:25Z). **Squash-Tree-Identität bewiesen:** `git diff fb40133 2d34f60` = LEER.
- CI Run `50356603042` auf Head `fb40133`: **success** (eigener `gh run view`-Abgleich, nicht nur User-Report).
- Master-HEAD vor Release-Metadaten: `2d34f60`. Vorläufer: `ebe444b` (538/#272), `15783f9` (CI-Fix #274), `d93b1e1` (537-Notizen/Tag).
- Letzter Release-Tag davor: `release/2026-12-18-SCRUM-537` → `d93b1e1`.

## Messergebnisse Prod (read-only, 2026-12-18) — Plan-Basis (Volltext: SCRUM-539 Kommentar 24758)
1. **Größte Firmengruppe = 1 Account.** 13 Accounts, alle 13 Roots (`Is_Group_Root__c=true`, 0× ParentId, `Descendant_Count__c=0`) — Hierarchie ungeladen (13 Singletons; „United Oil & Gas" unverknüpft). CPU-Limit des alten Guards (~200 Mitglieder) mit aktuellem Stand nicht erreichbar; 539-Fix gilt für 2000+-Szenarien (ac20-Fixture, künftige Hierarchieladung — Design offener Punkt 7). Nach User-Vorgabe trotzdem Vorbedingung für Backfill/Nightly.
2. **Nightly bereits eingeplant:** CronTrigger „SCRUM-521 Group Rollup Nightly" `0 0 3 * * ?` WAITING → nur Verifikation, kein `System.schedule` nötig.
3. **PSA-Basis:** 521-PS je an CLI-User + @user; keine weiteren echten User → Zielgruppe 3 PS × 2 User = 6 PSA-Zeilen erwartet.
4. **Manifest-Lücke (Delta-Regel, Lehre 536):** Delta 41 Pfade (537-Tag..2d34f60) — programmatischer Abgleich: exakt 4 ungedeckte Pfade: `GroupRollupTriggerTest`, `CustomerDuplicateService`, `SCRUM539DupGuardFieldFilterTest` (ApexClass) + `CustomerDuplicateGuardTrigger` (ApexTrigger) → in `scrum538-phase3-apex-ps.xml` ergänzt (dieser Commit).
5. **Layout:** committed (phase1, Member `Account-Account Layout`; master-File Section „Gruppen-Umsatz" mit Group_Size/Level/Open_Cases). Befund 468-Risiko (master-Blob ≠ Prod-Blob) → G0-Prod-Layout-Vergleich; **Retrieve hängt server-seitig in der Metadata-Queue** (200 s Polling ohne Ergebnis, zweiter Versuch im Hintergrund) — Strategie-Entscheidung G1: siehe Release-Log unten.
6. **Report-Ordner:** Top20 in Sales (Prod: Hidden, 537-Messung); accessType nicht API-änderbar → Sichtbarkeit = UI-Schritt (Human/PO), wie 537-Auflage 1. Kein Deploy-Blocker.

## Release-Log (wird während der Ausführung fortgeschrieben)
- **P1 Release-Metadaten:** Commit `3d4f6f8` (2d34f60..3d4f6f8, Direkt-Push; Verifikation HEAD==origin/master==ls-remote) — phase3 +4 Member (GroupRollupTriggerTest, CustomerDuplicateService, SCRUM539DupGuardFieldFilterTest, CustomerDuplicateGuardTrigger) + diese Notizen-Datei. Delta-Abdeckung programmatisch: 41 Pfade, exakt die 4 Lücken geschlossen.
- **G0:** Prod-Layout-Retrieve hängt server-seitig (Polling-Loop; 1.+2. Versuch 180/200 s ergebnislos; 3. Versuch Hintergrund, Deadline 20:19) → Strategie-Entscheidung G1 offen bis G0-Antwort.
- **Slot-Probe (20:10, check-only):** `validate --metadata ApexClass:GroupRollupService` lief sofort durch (kein Queue-Block!) und scheiterte mit 19 Komponenten-Fehlern — alle Feld-Referenzen (`Group_Size__c`, `Group_Level__c`, `Group_Open_Cases__c`, `Subtree_Won_Revenue_12M__c`: „Variable does not exist"/„No such column") → **Phase-3-Apex ist erst nach Phase-1-Feld-Deploy validierbar** (Haus-Reihenfolge zwingend, nicht nur Konvention). Deploy-Pfad funktioniert trotz hängendem Retrieve → Release nicht blockiert; Fallback ohne Layout: `--metadata`-Deploys (Manifest bleibt unangetastet, Tree clean).
- **G1 gestartet (async):** Validate Phase-1-Scope OHNE Layout (`--metadata` 8× CustomField + CustomObject:Group_Rollup_Korrection__c, `-l RunRelevantTests`) — Layout-Schritt folgt getrennt, sobald G0-Votum vorliegt. RunRelevantTests fährt die 538/521-Testklassen in Prod-Kontext mit = gleichzeitige Drift-Gate-Risikomessung (keine hartcodierten 005-User-IDs in den Testklassen, verifiziert per grep; known-failures-Registry enthält nur SCRUM-500-Eintrag).

- (Folgeschritte: G1/G2/G3, S1 PS, S2 Layout, G4 Guard-Nachweis, S3 Backfill, S4 Nightly, S5 Report, R Tag/Handoff)

