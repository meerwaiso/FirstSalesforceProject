# SCRUM-512 Notizen (Tester)

## Ausgangslage (read-back 2026-12-07)
- Bug: discountApprovalPanel rendert Labels, aber KEINE Werte (stale compiliertes Bundle). Ticket bei Tester-Agent, Spalte Testen.
- Hebel (b) vom Developer ausgefuehrt (24425): Bundle-Delete (Tooling-Readback 0 Records), Ne-Deploy 0AfWU00000dk5HZ0AY Succeeded, neue Component-Id 0RbWU000005EtjJ0AS (alt 0RbWU000005ElaT0AS), 3 Ressourcen, FlexiPage 0M0WU00000FMtzh0AD fresh (16:04:29Z), Source == Branch e61ca92.
- Architect APPROVED (24426). Repo unveraendert, PR #239 open, Head e61ca92.
- Wenn Probe weiterhin leer: Id-Theorie tot -> Fallback (a) actionOverrides-Toggle, Ticket zurueck zu Architect, dann Developer. Danach Eskalation an User. KEINE dritte Eigen-Theory.

## Meine Aufgaben
1. Probe _probe509c erneut: Value-Marker muessen auf true kippen:
   RB-6 share probe / 20 % / Pending (level Manager) / Meerwais Osmani / 12.500 / Historie Submitted|devops-agent|Manager
2. E2E-Spec tests/e2e/SCRUM-509-discount-panel.spec.ts (3 Tests; AC7 war rot am ersten Werte-Assert, AC5+AC10 gruen)
3. SCRUM-509-Sign-off (AC7/AC10-UI) haengt daran

## Fakten
- Test-Dateien liegen in wt-509b (Branch tester/SCRUM-509-round2): tests/e2e/_probe509c.spec.ts, SCRUM-509-discount-panel.spec.ts
- Fixture: DRQ-0003 = a0RWU00000Aocyn2AB (Owner = CLI-User, canDecide=false)
- Probe dumpft PANEL_HTML (kein Assert) — Marker per grep pruefen
- Runner: npx playwright test (globalSetup auth.setup, baseURL aus resolveOrg())

## ROOT CAUSE (User, verifiziert am Code e61ca92, 2026-12-07)
- discountApprovalPanel.js L35: this.data = {oppName, discountPct, reason, status, level, approverName, withoutDiscount, entries}; einziger Getter: canDecide (L56)
- discountApprovalPanel.html bindet BARE Names: {oppName} L13, {discountPct} L16, {reason} L19, {withoutDiscount} L22, {status}+{level} L25, {approverName} L28, for:each={entries} L39 -> Properties existieren nicht am Component
- Ergibt exakt das beobachtete DOM (Labels, leere Werte, leerer tbody, kein '-'-Fallback); jeder Redeploy war No-Op (Source veraendert nie)
- Cache-/Compile-/Id-Theorie (24419-24426) FALSCH. Fix: Bindings auf data.* oder Getter, unter SCRUM-509/PR #239 durch Developer; danach Tester-Re-Run AC7/AC10
- User-Anweisung: SCRUM-512 als SCRUM-509-Defekt schliessen

## RE-RUN nach Fix (2026-12-07 18:18, Fix e95aec0, Deploy 0AfWU00000dkA170AE)
- Probe _probe509c: 1 passed (15.6s) — ALLE Value-Marker true:
  RB-6 share probe / 20 % / 12,500 / Pending (level Manager) / Meerwais Osmani /
  Historien-Zeile Submitted|devops-agent|Manager|2026-12-06T22:44.
  Reason-Wert leer = Fixture Reason__c=null (erwartet, Label assertbar). Log: cache/scratch/probe509c-r4.log
- E2E SCRUM-509-discount-panel --all: 3 passed, 0 failed (0m21s) — AC7 rot->gruen.
  Log: wt-509b/.e2e-run/logs/SCRUM-509-discount-panel-20261207-181810.log
- Spec + Probe auf PR-#239-Head nachgereicht (test-only): neuer Head im Jira-Kommentar 24438+
- SIGN-OFF AC7/AC10-UI -> DevOps-Agent, Spalte Deployment

## Ergebnisse
- PROBE _probe509c (2026-12-07, 3. Lauf, nach Hebel b): 1 passed (16.2s). Panel vorhanden
  (C-DISCOUNT-APPROVAL-PANEL, Shadow offen), Template-Struktur wie Branch-HTML —
  aber ALLE Value-Marker 0: RB-6 share probe=0, 20 %=0, Pending=0, Manager=0,
  Meerwais Osmani=0, 12.500/12,500=0, Submitted=0, devops-agent=0.
  Labels rendern (Requested discount=2, Approval history=2), tbody leer, kein '-'-Fallback.
  DOM IDENTISCH zum Vor-Fix-Zustand — trotz neuer Component-Id 0RbWU000005EtjJ0AS.
  => ID-THEORIE TOT. agreed Pfad: Fallback (a) actionOverrides-Toggle.
- E2E SCRUM-509-discount-panel.spec.ts --all (17:09): 2 passed, 1 failed of 3 (27s).
  AC7 rot am ersten Werte-Assert (getByText('RB-6 share probe') not visible),
  AC5 + AC10 gruen. Log: wt-509b/.e2e-run/logs/SCRUM-509-discount-panel-20261207-170921.log
- URTEIL: NEGATIV. Id-Theorie tot. agreed Pfad: Fallback (a) actionOverrides-Toggle
  -> Ticket zurueck zu Architect (Spalte Review), dann Developer. SCRUM-509-Sign-off bleibt blockiert.