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