# SCRUM-571 Notizen — Tester-Agent

## Lage
- Ticket: SCRUM-571, Spalte Testen, Assignee tester-agent. PR #315, Branch feature/SCRUM-571-bestellnummer, Head aa6816f.
- Developer-Arbeits-Worktree: FirstSalesforceProject/.wt/571 (clean, in sync) — Tester arbeitet dort direkt.
- Offene Prüfpunkte (Architect, Kommentar 25175):
  1. AC5 auf REPORT-Ebene: Report filtert `equals` mit LEEREM Wert — trifft das blanks? Seed: Chance ohne + mit Nummer, Report in Org öffnen.
  2. OS-1: Lightning-Placement in beiden UIs (Classic-Layout im Repo, Lightning-RecordPage in der Org, force:detailPanel OHNE Feldkonfiguration).
- Stage-Wert in dieser Org: `Closed Won` (nicht `Won`).
- Smoke-Test: 2/2 grün, 24.8 s (2026-12-30).
- Org-Alias für sf CLI: `Test-Org` (Haus-Pattern aus SCRUM-562-Spec).

## Design-Fakten (aus docs/SCRUM-571-design.md, gelesen 30.12.)
- Felder: Account.Bestellnummer_Pflicht__c (Checkbox, default false), Opportunity.Bestellnummer_Kunde__c (Text 40), Opportunity.Bestellnummer_Status__c (Formula: IF(Account.Bestellnummer_Pflicht__c, IF(ISBLANK(Bestellnummer_Kunde__c), "Bestellnummer ZWINGEND - fehlt", "Bestellnummer erfasst"), "")).
- VR Bestellnummer_PflichtBeiWon: AND(ISCHANGED(StageName), ISPICKVAL(StageName,"Closed Won"), Account.Bestellnummer_Pflicht__c, ISBLANK(Bestellnummer_Kunde__c)). errorMessage nennt "Bestellnummer" UND "verlangt".
- Report: Sales/Chancen_Bestellnummer_Fehlt, Scope organization, Filter: Flag=1 (Checkbox-Wert "1"), Kunde leer (equals), offen. DeveloperName-Query per Tooling: SELECT Id FROM Report WHERE DeveloperName='Chancen_Bestellnummer_Fehlt'.
- PS SCRUM571_Bestellnummer: assigned an devops-agent + Meerwais Osmani (Read-back durch Developer + Architect, ich verifiziere selbst).
- Apex-Tests: SCRUM571BestellnummerTest (ac1..ac6) + SCRUM571BestellnummerFlsTest (negativ/positiv).

## Seed-Fixtures (tests/e2e/scr571-e2e-seed.apex)
- TEST-571-E2E-FLAG (Account, Flag=true)
- TEST-571-E2E-A ohneNummer (offen, Flag-Kunde, keine Nummer) -> MUSS im Report
- TEST-571-E2E-B mitNummer (offen, Flag-Kunde, BN-571-002) -> DARF NICHT im Report
- TEST-571-E2E-C keinFlag (offen, Nicht-Flag-Kunde) -> DARF NICHT im Report
- Cleanup nach Lauf: Opportunities A/B/C, dann Accounts FLAG/NOFLAG löschen (Kinder vor Eltern).

## Befunde (alle 30.12.2026 selbst gemessen)
- **Apex-Tests (Eigenlauf, nicht Developer-Report übernommen):** `sf apex run test --tests SCRUM571BestellnummerTest --tests SCRUM571BestellnummerFlsTest` -> Run **707WU00001drFXr**, Outcome Passed, **7/7 Pass, 0 Fail**, 10.0 s.
- **AC2/OS-1 Lightning:** Felder rendern auf beiden Record-Seiten (DOM-Probe): Chance Details-Tab -> `listitem "Bestellnummer (Kunde) Bestellnummer ZWINGEND - fehlt"` + Button `"Edit Bestellnummer des Kunden"`; Kunde Details-Tab -> Button `"Edit Bestellnummer zwingend"`. **Classic-UI nicht erreichbar:** Instanz-URL/<RecordId> leitet auf `/lightning/r/...` zurueck (Lightning-only-Org) — dokumentiert, kein Defect.
- **AC5 LEER-FILTER OK:** `equals`+leer trifft blanks — Fixture B (mit Nummer) und C (ohne Flag) ausgeschlossen, A gefunden (Total 1 bei CloseDate im Fenster). Architect-Verdacht zum Leer-Filter damit WIDERSPROCHEN.
- **AC5 DEFECT (Datums-Scope):** Lightning-Runner-Default `Close Date: Current FQ (01.10.2026 - 31.12.2026)` blendet Chancen ausserhalb des Current FQ **stumm** aus. Falsifikation messbar: A mit CloseDate +30T (2027-01-29) -> stabil Total **0** (8 reads/35 s + Revert-Test); A mit CloseDate heute -> Total **1**, Zeile A mit allen 5 Spalten (Chance, Kunde, Betrag 1.000,00 €, Close Date 30.12.2026, Owner devops-agent). SOQL-Prädikat count = 1 in beiden Faellen. -> Bug-Ticket + Story zurueck zu Developer.
- Report-Id: 00OWU00000STmyn2AD (Spec loest per DeveloperName auf, nie hartcodiert). `SELECT Id FROM Report` funktioniert mit NORMALEM `sf data query` (ohne -t); mit -t: "sObject type 'Report' is not supported".
- Fixture-IDs: A=006WU00000WAra5YAD, B=006WU00000WAra6YAD, C=006WU00000WAra7YAD; ACC FLAG=001WU00002R2TIIYA3, NOFLAG=001WU00002R2TIJYA3. Seed jetzt idempotent (delete-first), A CloseDate=+30T = Repro-Zustand fuer den Bug.
- Spec: tests/e2e/SCRUM-571-bestellnummer.spec.ts — AC5-Test rot (Defect-Nachweis, wird nach Fix gruen), AC2/OS-1-Test gruen.
- Wegwurf-Probes scratch-probe-571{,b,c,d,e}.js vor Commit geloescht (nicht committen).