# SCRUM-564 Notizen (Architect) — gehärtete Befunde

- Survey: origin/master @ 5aa13b7 (25.12.2026). Shared Checkout stand auf feature/SCRUM-424 mit fremden Dateien — nicht angefasst, eigener Worktree unter scratch/wt-564.
- Absence__c: Obj exists in Test-Org (2 Saetze) UND Prod-Org (Tabelle da, 0 Saetze) — gemessen via `sf data query "SELECT Count() FROM Absence__c"` je Org. Objekt liegt NICHT im Repo (org-only, seit SCRUM-457) → nur lesen, nie re-deployen. Felder aus AbsenceSyncHandler.cls: Absent_User__c, Deputy__c, Start__c, End__c.
- Product2 in Test-Org: 26 Saetze (gemessen 25.12.) → Lookup taugt fuer Scope-Filter.
- Serial uniqueness Haus-Pattern: Demo_Devic__c.Serial_Number__c hat `<unique>true</unique>` + Guard-Klasse (SCRUM-468) — verifiziert per field-meta.xml.
- Working-days Haus-Pattern: CaseReminderService ADR-2 = Mo-Fr, KEIN Feiertag/BusinessHours; ReferenzanfrageService.workingDaysSince = zaehlt Werktage. Feiertag__c existiert im Repo, wird aber nicht ausgewertet.
- Self-approval Haus-Pattern: DiscountApprovalService Z.467: `Current_Approver__c == Requested_By__c` → Exception. Approver-Rolle via Config; hier neu: PS-Mitgliedschaft (SCRUM-467-Befund: Rollen sind unassigned, Diskriminator = PS).
- Mail-Limits Haus-Pattern: RealignmentNotify — sendEmail ≤10/Transaktion, ≤100 To, getEmailInvocations()-Check, Queueable-Chunks.
- Manager-Eskalation Haus-Pattern: ReferenzEscalationBatch → User.ManagerId, Fallback ohne Manager = Log.
- Text-Formula-Felder: OHNE `<length>` (Deploy verweigert, SCRUM-394 verifiziert).
- FLS-Fallback 459/505: Trigger-DML laeuft im FLS-Modus des agierenden Users → jede PS, die einen Schreibpfad feuern kann, braucht Edit-FLS auf jedem geschriebenen Feld (auch required=false-Lookups, SCRUM-550-Befund).
- Jira: transition-ID fuer "In Bearbeitung" = 21 (SCRUM-Board). Assignee-String: developer-agent.
- Offene Defaults im Design: Q1 QM+Sales, Q2 Rolle via PS, Q3 Mo-Fr, Q4 zwei Stufen; O-2 Move-Alt-Kunde bleibt Open; O-6 Service liest keine fremden Statements.