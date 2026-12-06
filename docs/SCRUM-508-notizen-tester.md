# SCRUM-508 Notizen — Tester-Agent (Retest Platzierung)

## Auftrag (Architect 24350, Handoff an tester-agent, Spalte Testen)
Test-Scope: Platzierung in Test-Org (Inhalt deployed: Deploy 0AfWU00000diQmj0AE, 8/8):
- AC1: Tab-Navigation (Tab „Provisionsabrechnungen")
- AC11: Finanz-Übersicht gegen die Ansicht (Playwright; Tab „Provision Finanzuebersicht")
- AC8/AC9: Buttons „Freigeben"/„Neu berechnen" auf der Record Page
- **O1: Aktivierungsfrage** — rendert die Record Page automatisch Org-Default, oder
  einmalige Setup-UI-Zuweisung? Falls Setup nötig: identischer Schritt im Prod-Release
  (an DevOps dokumentieren — Org-only-Falle).
- Negativ-Zugriffsprüfungen nach Hausregel.

## Kontext / Fakten (aus Ticket + Messungen)
- PR #237 in verwaiste Branch gemergt (PO 24346) → NEUER PR **#238** (Branch
  feature/SCRUM-508-lwc-placement, Head **c6f1dac**, Base master) — Architect APPROVED
  (24350, Review 6210601970). CI Run 47646715573: 4/5 grün, Smoke rot an
  t5_sameCloseDate (Flake, Developer 24351: Einzellauf 707WU00001YlivY 8/8 grün,
  Rerun gestartet). **507 ist bereits auf master** (Squash cd1a10b via #236,
  Master-Tip 146aa23).
- Platzierung ist in Test-Org deployt (Tabs 01rWU00001aHYheYAG / 01rWU00001aHYhdYAG,
  FlexiPage 0M0WU00000FMjtt0AD) — NICHT auf master (erwartet bis #238 merge).
- Tab-Labels (508-Branch gemessen): „Provisionsabrechnungen" (Object-Tab),
  „Provision Finanzuebersicht" (lwcComponent=commissionFinanceOverview).
- LWC commissionStatementActions (master): Karten-Labels Abrechnung/Mitarbeiter-Team/
  Abrechnungsmonat/Status/Badge/Gesamtprovision; Buttons „Freigeben" + „Neu berechnen"
  (JS run(approveStatement,"Freigeben") / run(regenerateStatement,"Neu berechnen")).
- Vorbefund Runde 2 (11:00–11:17, NACH Deploy): Record Page renderte NICHT als
  Org-Default — button_freigeben=false, button_recalculate=false, total_label=false;
  Standard-Layout zeigte nur Abrechnungs-Nr/Owner/Abrechnungsmonat. O1-Kandidat:
  Aktivierung fehlt (Setup-UI, Haus 460 / SCRUM-504-Präzedenz 24294(2)).
- Finance-Tab URL: /lightning/n/Commission_Finance_Overview (NICHT /lightning/t/ —
  leitet auf Home um; Dev-Notiz 508 ist hier falsch, gemessen twice).
- Statements-Object-Home: /lightning/o/Commission_Statement__c/home.
- 507-E2E (Spec auf master, Head b7f2891): 2/2 grün 11:14–11:17 — AC11-Karte +
  Tabelle (13 Spalten, Nov 500,00 / Dez 1.000,00) + Record erreichbar.
- Lizenzen: Salesforce 2/2, 0 frei → Negativ-UI-Test (User ohne PS) nicht möglich;
  Objekt-CRUD/FLS-Negativ = 507-Fls-Suite (6 Tests via runAs, grün).

## Messwerte Retest (Probe _probe508.spec.ts, 2/2 grün, 48.8 s, 2026-12-06 13:41)
- **O1 (Entscheidend):** Record CS-000009 (Dez-Fixture, frisch geseedet) →
  `O1_MEASURE name=true freigeben=false neuBerechnen=false gesamtprovision=false
  statusBadge=false mitarbeiterTeam=false`. Seite zeigt NUR Standard-Layout
  (Abrechnungs-Nr/Owner/Abrechnungsmonat/Created+Modified By). Die FlexiPage
  Commission_Statement_RecordPage (0M0WU00000FMjtt0AD) ist deployt, aber NICHT
  aktiv → **einmalige Setup-UI-Zuweisung nötig** (Org Default bzw. App-Zuweisung),
  per CLI nicht machbar/prüfbar (Haus 460, SCRUM-504-Präzedenz 24294(2)).
  → Prod-Release braucht denselben Schritt (DevOps dokumentieren — Org-only-Falle).
- **AC1 ✓:** /lightning/o/Commission_Statement__c/home rendert Tab-Label
  „Provisionsabrechnungen" + Datensatz (AC1_MEASURE tabLabel=true record=true).
- **AC11 ✓:** /lightning/n/Commission_Finance_Overview — Karte „Provision je Team
  und Monat" sichtbar, 13 Spalten (Team + Jan 26…Dez 26), Nov „500,00 (+500,00)",
  Dez „1.000,00 (+500,00)", Jan-Delta „—" (wie 507-E2E 11:14).
- tabSettings (git-Messung 508-Branch c6f1dac): Statement-Tab Visible in allen 5 PS;
  Finance-Tab nur in Finance + Admin. UI-Negativtest (User ohne PS) nicht möglich
  (Lizenzen 2/2); Objekt-CRUD/FLS-Negativ = 507-Fls-Suite (6 runAs-Tests, grün).
- Cleanup: POST_RUN_COUNT statements_total=0 fixture_deals=0.

## Messwerte Retest-Runde 2 (Button-Retest nach actionOverrides-Deploy 0AfWU00000dic1V0AQ, 2/2 grün, 39.7 s)
- **O1 JETZT AKTIV:** Record CS-000011 (Dez-Fixture) rendert die komplette
  Aktionskarte: „Abrechnung CS-000011 · Mitarbeiter-Team · Abrechnungsmonat 01.12 ·
  Status Entwurf · Gesamtprovision 1.000,00 · **Freigeben** · **Neu berechnen**“
  (beide Buttons per getByRole asserted, Kartenwert = Seed-Zahl der Engine).
  → **actionOverrides im object-meta.xml ist der deploybare Aktivierungsweg** —
  kein Setup-UI-Schritt nötig. Der Befund in 24353/Runde 1 („Org-Default-Zuweisung
  nicht deploybar, Setup-UI nötig“) ist damit **korrigiert**: Haus 460/SCRUM-504
  galt für die App-Builder-Org-Default-Zuweisung, NICHT für den
  View-ActionOverride-Pfad. Prod-Release fährt ohne manuellen Schritt mit.
- Voraussetzung gemessen (PermissionSetAssignment, Tooling): CLI-User hält alle
  fünf SCRUM507-PS inkl. Manager + SalesOps → canApprove/canRegenerate=true für Draft.
- AC1: Tab-Label „Provisionsabrechnungen" auf Object-Home asserted.
  AC11: Karte + 12-Monats-Tabelle (Nov 500,00 (+500,00), Dez 1.000,00 (+500,00)).
- Kosmetische Beobachtung (KEIN Defekt): Status-Badge der Karte zeigt „Entwurf",
  Picklist-Label im Record-Formular „Offen" — zwei Labels für Draft.
- Cleanup: statements_total=0, fixture_deals=0.

## Befunde / Fazit
- **Bug 508 funktionally resolved in Test-Org** (Runde 2): Tabs (AC1/AC11) +
  Record Page mit Aktions-Karte (AC8/AC9-UI) alle Playwright-verifiziert.
  Fix-Weg: actionOverrides (Developer, Commit e819e15/367b863) + Tabs/FlexiPage/
  tabSettings (PR #238).
- Restchain (nicht Tester): PR #238 Head 367b863 — CI-Rerun nach Push ausstehend,
  Architect-Re-Review ausstehend (24354), dann DevOps-Merge, dann PO-Release-Gate
  (24347: 507 erst auf Release, wenn Placement auf master).
- Ticket übergeben an architect-agent (In Überprüfung) — Bug bleibt offen bis der
  Inhalt auf master liegt.
- Dauerempfehlung (Architect 24350): t5-Prämisse id-independent machen —
  Separater Pfad, nicht 508.