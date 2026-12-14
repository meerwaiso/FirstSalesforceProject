# SCRUM-529 Notizen (Architect)

- Survey: origin/master @ 6fccbc6 (2026-12-14).
- Haus-Pattern SCRUM-516 LeadScore ist die fast identische Form (Score 0–100,
  Config-Gewichtung, Rebuilder-Backfill, Read/Config-PS-Paar, Config-Trigger→
  executeBatch). Dateien: classes/LeadScoreConfig|Handler|Service|Rebuilder.cls,
  triggers/LeadScoreTrigger|LeadScoreConfigTrigger.trigger,
  permissionsets/SCRUM516_LeadScore_{Read,Config}.permissionset-meta.xml.
- 516-Belege für FLS: Config-Read läuft unter FLS des Acting Users (gemessen
  449/487/505) → loadOnce() mit loadFailed-Resilienz; Read-PS gibt Config-Read
  an alle (R1/OP-1). Score-Feld editable=false in PS, Trigger schreibt trotzdem
  (516 live).
- PS-Regeln: keine User-objectPermissions (516-Kommentar, gemessen 2026-11-29);
  Required-Felder nehmen keine fieldPermissions (505(a)); Formula-Felder nicht
  FLS-setzbar; Text-Formel ohne <length> (394).
- Config-Object-OWD ReadWrite = Haus 487/516. groupingsDown FLAT, scope=org
  source-persistabel, Report-Level-Sharing = Org-Schritt (394).
- Report-Spalten-Namen nie raten: sf api request rest
  /services/data/v62.0/analytics/reportTypes/Account (516/394-Lehre).
- Sprint-Feld über jira_get_issue (fields=...sprint) nicht zurückgegeben →
  PO gefragt.
- Worktree: /home/fino/.hermes/profiles/architect-agent/cache/scratch/wt-529,
  Branch feature/SCRUM-529-account-data-quality von origin/master.
