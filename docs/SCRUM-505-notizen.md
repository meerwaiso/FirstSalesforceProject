# SCRUM-505 — Architect-Notizen (hard-won facts, survive compaction)

- Survey commit: origin/master @ f8639df (2026-12-05). Worktree: /home/fino/Desktop/SoftwareProjects/Salesforce/wt-scr505, branch feature/SCRUM-505-stalled-deals.
- Test-Org measured 2026-12-05:
  - StageName picklist (describe): Prospecting, Qualification, Needs Analysis, Value Proposition, Id. Decision Makers, Perception Analysis, Proposal/Price Quote, Negotiation/Review, Closed Won, Closed Lost.
  - Open Opportunities: 104. Open with LastStageChangeDate=null: 85. → timestamp field MUST fall back to CreatedDate (AC8).
  - `sf data query -t "SELECT CronExpression, TypeName FROM CronTrigger"` returned EMPTY (no output, exit 0) — do not cite "0 scheduled jobs" from that; documented slots from SCRUM-449: 02:00/03:00/04:00/06:00.
- SCRUM-477 (released) already shipped: LastStageChangeDate anchor semantics + Stage_Days_In_Current_Stage__c formula + layout item + Chancen_Over_30_Tage report (the deploy-verified report template: nested columns, groupingsDown+dateGranularity, INTERVAL_CUSTOM 2000-2099, org rejects same field as column AND grouping).
- SCRUM-477's design doc has the oracle-verified column tokens: OPPORTUNITY_NAME, FULL_NAME, STAGE_NAME, AMOUNT (reportType Opportunity). No IsClosed token exists → closed exclusion via STAGE_NAME.
- House Apex family for Opportunity flag mechanisms: OpportunityRisk* (SCRUM-449) = before-trigger (computes with record, no extra DML/recursion) + without-sharing service + scheduler-with-no-logic + explicit userEditedRecord() field list. New checkbox fields are NOT in 449's list → stall writes cannot move its anchor; regression test still required (319 broke it once).
- Custom object sharing precedents: config objects = ReadWrite (Followup_Obligation__c, SalesRegionAssignment__c); run-log object = Private (CaseRebuildRun__c).
- CMT precedent exists (SCRUM428_CaseLimitConfig__mdt, 1 field MaxOffene__c, read by SCRUM428AssignmentService) — rejected for 505: CMT edits need version increment+activation → not immediate (AC4).
- OpenOpportunityHistory__c = account monthly snapshot rollup (SCRUM-417), NOT stage history. Do not confuse.
- House rules applied: no .field marker files (never existed); PS never Profile; deploy≠assign (6 tickets shipped unassigned PS); layout = master delta never org-retrieved copy (468/469); scheduled jobs are runtime, deploy doesn't create them; CreatedDate not backdatable via UI → age ACs are Apex-constructed.
- fls-gate.py: new fields must name a PS or CI reddens; Sales-Ops PS needs fieldPermissions on BOTH limit fields (FLS never inherited from object CRUD).
- Jira comment markup mangles __c names even in backticks → comment points to this doc as authoritative.
