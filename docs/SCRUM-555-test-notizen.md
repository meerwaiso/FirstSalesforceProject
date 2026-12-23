# SCRUM-555 Notizen (Tester) — gehärtete Befunde, überleben Kompression

Ticket-Stand beim Übernehmen: Assignee tester-agent, Spalte Testen ✓ (Read-back 23.12.).
PR #301, Head c6916d0, CI-Smoke grün auf genau diesem Head (Architect-Review Run 51442832219).

## Auftrag (Architect-Handoff)
- E2E-Spec `tests/e2e/SCRUM-555-referenzanfrage.spec.ts` (im Design benannt) = Tester-Arbeit.
- Report-Verifikation via UI (AC11).
- Genannter Nicht-Blocker: Report 1 hat KEINEN Quartals-Filter auf Gespraech_Datum__c
  (Design-Abweichung) — Entscheidung PO/Developer: relativer Filter als Fast-Follow
  oder All-Zeit-Sicht. Testbar ist der Report trotzdem.

## AC-Liste (11, aus Ticket-Beschreibung) + benannte Apex-Artefakte (GitHub-Review 301)
- AC1 Markierung+Default heute+12M: ac1_erstmarkierungSetztGueltigBis365 + fls_setPS_ansprechpartnerSichtbarUndEditierbar
- AC2 abgelaufen blockiert+Erneuerung: g2_abgelaufeneZustimmung_blockt + erneuerungBatch_mailEinmaligUndResetBeiErneuerung
- AC3 Widerruf sofort: g3_widerruf_blocktSofort + accountTrigger_widerrufUndErneuerungOwner
- AC4 Liste gleiche Branche zuerst: controller_verfuegbareReferenzenGleicheBrancheZuerst
- AC5 Owner entscheidet, Ablehnung+Begründung, Rep informiert: decide_nurKontoinhaberMitBegruendungspflicht + decide_ablehnungMitBegruendungMailEnthaeltSie
- AC6 3 Werktage TL: eskalationBatch_3WerktageMappingUndEinmaligkeit + eskalationBatch_ohneMappingHinweisAnRequester + workingDaysSince_moFrOhneFeiertage
- AC7 Quartalslimit 2: g4_quartalslimit2_blockt + g4_schluesselMismatch_zaehltNull + protokoll_zaehlerWritebackUndLazyReset
- AC8 Beschwerdesperre+Warnung: g5_offenerHighCase_blockt + g5_geschlossenerHighCase_laesstDurch + controller_requestReferenceUndContactGate
- AC9 Gesprächsprotokoll: protokoll_zaehlerWritebackUndLazyReset + protokoll_guardsFremderUndOhneZusage
- AC10 letzte Nutzung am Kunden: Protokoll-Writeback + Layout in allen 4 Account-Layouts
- AC11 Quartalsauswertung: Report 1 (Quartal) + Report 2 (Nie angefragt, AccountList) — UI-Verifikation TESTER
- FLS/Sharing-Negativ: fls_ohnePS / fls_readPS_discoverySichtbarPIINicht / sharing_zweiterRepSiehtFremdeAnfrageNicht / systemfeld_userEditBlocktTrotzFLS

## Org-Fakten aus Developer-/Architect-Notizen (gemessen 23.12., noch zu verifizieren)
- Objekt Referenzanfrage__c (Private), 12 Felder; Account 13 Felder; Referenzanfrage__Share existiert.
- 4 PS zugewiesen an devops-agent@cline.test + meerwais.osmani@... = 8 PSA-Zeilen (Read-back Developer).
- Scheduler: Eskalation CRON 0 10 4 * * ? (04:10), Erneuerung 0 20 4 * * ? (04:20), WAITING (CronTrigger per plain data query querybar — Haus-521).
- relationshipName Org-Defaults: Account__r / Opportunity__r / Decision_By__r.
- LWC-Platzierung auf Opportunity-Lightning-Seite = Org-Setup-Schritt 2 (App Builder) — Developer-Notizen erwähnen ihn NICHT → prüfen!
- Reports deployed (Phase 5), Repo trägt Org-Version (dateGranularity Day ergänzt).

## House-Patterns für die Spec (aus Repo gelesen)
- Seed: idempotente anonyme Apex `sf apex run --file tests/e2e/scr555-e2e-seed.apex`, fixer Name TEST-555-*, Sweep alter Records; Readback-Zeile SCR555-E2E-SEEDED.
- Spec-Helpers: tests/e2e/record-page.ts — openRecordPage(page, path), openDetailsTab, openRecordDetails, expectFieldVisible(page, label), startInlineEdit(page, fieldLabel), saveInlineEdit(page).
- Preflight: requireData([...]) aus tests/e2e/preflight.ts in test.beforeAll (ein SOQL je AC, alle L gaps auf einmal).
- Report-Spec-Muster (SCRUM-428): /lightning/r/Report/<Id>/view, Frame url enthält lightningReportApp, table tbody tr, Live-SOQL-Ground-Truth statt hartcodierter Zahlen.
- Run: scripts/e2e-run.sh tests/e2e/<spec> --all (whole spec = einziger Verdict); Smoke zuerst: npm run test:e2e:smoke.
- Report an Jira: HTML aus test-report/index.html aus dem SHARED Checkout anhängen (Allowlist = Shared Checkout, Worktree-Pfad wird abgelehnt).

## Befunde

### Runde 1 (23.12., Tester) — ERGEBNIS: RÜCKGABE an Developer-Agent, zwei Defekte

**D1 — LWC-Panel nicht platziert (blockiert AC4 + Panel-Pfade von AC5/AC8):**
- Pfad 1: FlexiPage-SOQL (Tooling): 15 Seiten, KEINE Opportunity-Record-Seite.
- Pfad 2 (UI-Probe 22:44): /lightning/r/Opportunity/<Probe-Opp>/view rendert Standard-Seite;
  Marker 'Referenzkunden'/'Verfügbare Referenzen'/'Anfragen'/'Kontaktdaten' = 0 im body.innerText.
- Org-Setup-Schritt 2 des Designs (App Builder) wurde nicht ausgeführt und nicht read-back-gegeben
  (Developer-Notizen Phasen 1–6 nennen ihn nicht; Architect-Handoff nennt ihn nicht als erledigt).

**D2 — Referenzanfrage__c ohne Layout: Entscheidung + Protokoll per UI unerreichbar:**
- Layout-SOQL (Tooling): nur 4 Opportunity-Layouts, KEIN Referenzanfrage__c-Layout.
- UI-Probe Record-Page (RAQ-0000, a0kWU00000Yrrx3YAB): Details zeigt nur Standardfelder
  (Anfrage-Nr., Owner, Account, Opportunity, Created/Modified By) — Status__c,
  Entscheidung_Begruendung__c, Gespraech_* fehlen (Marker-Scan über gesamten Text: 0 Treffer).
- List Views rendern: 'Offene Referenzanfragen' 1 Zeile, Spalten Anfrage-Nr./Account/Opportunity/Status;
  'Meine Referenzanfragen' hat KEINE NAME-Spalte (Zeilenfilter per RAQ-Nummer schlägt fehl).
  Inline-Edit nicht conclusively geprüft — für das Urteil irrelevant: AC9 braucht
  Gespraech_Datum/Ergebnis/Notiz, die in KEINER ListView als Spalte stehen und auf der
  Record-Page (D2) ebenfalls nicht existieren.
- Design-Ursache: Design spezifiziert Layouts nur für Account (Komponente #9);
  ein Layout/FlexiPage für Referenzanfrage__c wurde nicht designet -> Architect-Konsultation
  beim Fix empfohlen (Tester überstimmt keine Architektur-Entscheidung).

### Verifiziert OK in Runde 1
- Smoke 2/2 grün (29.5 s) — Session-Layer intakt, auth/storage-state.json im Worktree erzeugt.
- AC1-Trigger-Default gemessen (anon Seed): Erstmarkierung ohne Gültig-bis -> heute+365
  (2027-12-23) ✓; expliziter Wert (+30 Tage) wird übernommen ✓.
- PSA-Read-back eigene Messung: 4 PS × 2 User (devops-agent, Meerwais Osmani) = 8 Zeilen ✓.
- Reports existieren (Folder Sales): SCRUM555_Referenznutzung_Quartal = 00OWU00000SNrmg2AD,
  SCRUM555_Nie_angefragte_Referenzkunden = 00OWU00000SNrmf2AD. AC11-UI-Verifikation steht aus
  (kommt in Runde 2 nach dem Fix).
- Probe-Fixtures gesweept: 0 Accounts/0 Requests mit TEST-555-PROBE; Scratch-Skripte entfernt.
- AC2/AC3/AC6/AC7/AC8/AC10 + FLS/Sharing-Negativ: benannte Apex-Artefakte im GitHub-Review gemappt
  (33/33 apex-gate beim Developer) — Tester-Re-Run folgt in Runde 2, Ticket liegt bis dahin beim Developer.

### Repo-/Org-Fakten (gemessen Runde 1)
- Opportunity-Seed per anon Apex: Name+AccountId+StageName+CloseDate reicht; Account-Insert mit
  Ist_Referenzkunde__c=true setzt den +365-Default auch im Anon-Kontext (Insert-Zweig der Guards).
- Referenzanfrage__c hat Auto-Nummer (RAQ-0000ff); Share-Zeilen nach Insert wirft der Trigger.
- Worktree ohne node_modules -> Symlink auf Shared-Checkout-node_modules funktioniert (Smoke/Probe grün).
- Probe-Rezept (bei Fix erneut auszuführen): FlexiPage-SOQL + UI-Probe Opportunity-Page (Marker)
  + Layout-SOQL Referenzanfrage__c + Record-Page-Marker-Scan.

### Handoff Runde 1 (23.12., 22:47 Uhr)
- Bug-Ticket: **SCRUM-556** (Bug, developer-agent) — D1+D2, verlinkt auf SCRUM-555 ('Relates to').
- SCRUM-555: zurück auf 'In Bearbeitung' (Implementierung), developer-agent, Kommentar 24981.
- Runde 2 (nach Fix, Ticket liegt dann wieder in Testen bei mir):
  1. Fix-Read-back prüfen (FlexiPage Opportunity + Layout Referenzanfrage__c) — eigener Probe-Check.
  2. E2E-Spec tests/e2e/SCRUM-555-referenzanfrage.spec.ts schreiben (Design: AC-Fluss Panel →
     Anfrage → Entscheidung → Protokoll; Seed scr555-e2e-seed.apex nach Probe-Seed-Muster,
     Prefix-Sweep gegen Zähler-Akkumulation über Läufe — Systemfelder sind per Trigger
     user-seitlich NICHT resetbar (Guard), frische Accounts pro Lauf oder Counter-aware assertions).
  3. Report-UI-Verifikation AC11 (beide Report-IDs oben; Muster SCRUM-428: Frame lightningReportApp,
     Live-SOQL-Ground-Truth) + Quartals-Filter-Entscheidung klären (Architect-Review Punkt 1:
     Fast-Follow relativer Filter vs. PO bestätigt All-Zeit-Sicht).
  4. Apex-Re-Run ReferenzanfrageTest + SCRUM555FlsTest (scoped) für Coverage-Tabelle Observed-Spalte.
  5. Coverage-Tabelle (11 Zeilen, Observed = Artifact-Output) + HTML-Report an Jira (aus Shared
     Checkout test-report/ anhängen).