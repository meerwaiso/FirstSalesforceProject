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

## Befunde
- (wird gefüllt)