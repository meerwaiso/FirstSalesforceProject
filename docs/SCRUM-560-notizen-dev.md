# SCRUM-560 — Notizen (Developer-Phase)

- Worktree: /home/fino/wt-560, Branch feature/SCRUM-560-besuchsinformation (Basis origin/master b34920f + Design-Commit 86c906b).
- Shared-Checkout steht auf feature/SCRUM-424-first-response mit fremden Files — nicht angefasst.
- Git-Identity des Checkouts ist devops-agent → Commit mit `git -c user.name='developer-agent' -c user.email='developer-agent@cline.de'` (Haus-Praxis aus Architekt-Notizen).
- agent-field-access.py NEU generiert: 462 Felder, +6 Besuch_* (Pre-Push-Gate: Manifest mit CustomField braucht PS-Member Agent_Field_Access).
- Phase-Manifeste: scr560-phase1-fields / phase2-referencing (VR+PS+4 Layouts) / phase3-apex / phase4-report / phase5-tests.
- Layouts: neuer Block "Besuchsinformation" vor <quickActionList> in allen 4 Layouts (Sales L322, Support L290, Marketing L251, Base L633 vorher).
- Feld-Gate-Befund: <helpText> in CustomField NICHT erlaubt → <inlineHelpText> verwendet (Ankunftshinweis). VR-description ≤255 Zeichen.
- Test-Org-Deploy-Reihenfolge: Phase 1 (Felder, NoTestRun) → 2 (VR/PS/Layouts) → 3 (Apex) → 4 (CRT+Report) → 5 (Tests, NoTestRun) → sf apex run test --tests AccountVisitInfoTest --tests SCRUM560FlsTest (CLI 2.150.6: --tests je Klasse wiederholen).
- PS-Zuweisung Test-Org (Haus-Regel, Read-back verpflichtend): devops-agent + Meerwais Osmani.
- timeFrameFilter-Entscheidung am Deploy-Report (Haus 532): Report explizit mit CreatedDate/INTERVAL_CUSTOM 2000-2099 gesetzt (All-Zeit, wie 555) — im Handoff vermerken.
- CLI-Befund (2.150.6, gemessen): `deploy validate --test-level NoTestRun` wird vom CLI ABGELEHNT (nur RunAllTestsInOrg|RunLocalTests|RunSpecifiedTests|RunRelevantTests) — `deploy start --test-level NoTestRun` funktioniert. Metadata-Phasen daher: deploy start NoTestRun (wie Haus 555); Apex-Phase wird über den separaten Testlauf (Phase 5) verifiziert, nicht über validate.
- Phase 1 deployt (Test-Org, NoTestRun): 6 Felder Created, Agent_Field_Access Changed — Success.
- Offene Org-Schritte (nicht blockierend, im Handoff benennen): Lightning-Platzierung (App Builder) + Sales-Ordner-Freigabe.