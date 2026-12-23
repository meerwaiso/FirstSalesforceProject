# SCRUM-553 Notizen (Architect) — hart erkämpfte Befunde

- Survey-Basis: origin/master @ 8d700dc (fetch 23.12.2026). Worktree: ~/.hermes/profiles/architect-agent/cache/scratch/wt-scrum-553, Branch feature/SCRUM-553-demo-reservation.
- Test-Org read-only gemessen 23.12.: Demo_Devic__c = 0, Loan_Record__c = 0 (Fixtures nötig, "0" ist kein Nachweis).
- SCRUM468_Writeoff zugewiesen: Meerwais Osmani + devops-agent (PermissionSetAssignment). → AC4-Diskriminator in Test-Org vorhanden.
- Demo_Reservation__c existiert nicht (Query INVALID_TYPE) — Name frei.
- Loan-Datumsfelder sind required=false (Haus: Guard erzwingt mit addError). required=true blockiert fieldPermissions-Deploy (SCRUM-505 gemessen) + fls-gate exempted required.
- Notification-Haus: in-app = FeedItem (OpportunityOverdueNotification), E-Mail = inline Messaging.SingleEmailMessage (CampaignOverBudgetNotifier/KontingentNotifyJob), KEIN EmailTemplate-Verzeichnis im Repo. E-Mail-Limit-Check vor Versand (Haus 428/537).
- Cron-Slots: 03:00 GroupRollupNightly + 06:00 OpportunityOverdue house-reserviert; 04:00 = SCRUM-550-Vorschlag → 553 nimmt 04:30.
- System.schedule = Org-Step (Laufzeitobjekt), kein Deploy — Haus 550: "deployed aber nie" ohne Org-Step.
- Related-List-Sortierung nicht source-controllable (Haus 432: kein sort-Element) → Org-Step.
- Layouts: nur Classic im Repo; Account-Account Layout ist das gepflegte Account-Layout (hat custom related lists: OpenOpportunityHistory__c.AccountId__c, Realignment_Move__c.Account__c). flexipages/-Verzeichnis = nur Util-Seiten, keine Record-Pages.
- Demo-Device-Layout hat schon Related List Loan_Record__c.Loan_Devic__c (Muster für zweite Related List).
- LoanRecordGuard: beforeInsert bulk-device-query + batch-local openInBatch + addError "already on loan to X" — AC6-Erweiterung hängt dort an; Pickup-Loan-Insert muss NACH dem Reservierungs-Update laufen (Status schon Picked_Up im Buffer → keine Selbst-Blockierung).
- DemoDevicWriteoffGuard-Muster: Marker-PS ohne Rechte, eine PSA-Query pro Save, $User.Id = Running User.
- Formula-Checkbox-Filter-Haus: Overdue_Today__c → ListView SCRUM468_Overdue (gemessen live, 2 Rows) → 553 nutzt Formula Reservation_Upcoming_4W__c für Report-Filter.
- Report: scope org ist source-persistiert; Report-Level-Sharing ("all users") = Org-Step. Report-Typ-Haus: SCRUM483/SCRUM550-Shape (baseObject = Custom-Object).
- Jira-Kommentar kurz halten (lange Bodies werden abgeschnitten, SCRUM-538 gemessen) — Spec steht hier und im Design-Doc.