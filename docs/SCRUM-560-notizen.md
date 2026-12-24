# SCRUM-560 — Notizen (Architekt-Phase)

- Design-Commit: docs/SCRUM-560-design.md auf feature/SCRUM-560-besuchsinformation (Basis origin/master b34920f).
- Kollisionscheck: grep „Besuch|Anmeldung|Schutzausr" in objects/Account/fields/ = 0 Treffer (b34920f). Prefix Besuch_ frei.
- Haus-Belege, alle in-repo verifiziert am 2026-12-24:
  - VR-Muster Pflicht-wenn-Kennzeichen: objects/Account/validationRules/LockReason_PflichtBeiGesperrt.validationRule-meta.xml (AND + ISBLANK, deutscher errorMessage).
  - Audit-Felder-Text-statt-Lookup: Last_Contact_By__c (Description verweist auf 504 ADR-2: keine User-FLS-Abhängigkeit).
  - PS-Split 504: SCRUM504_LastContact (user, editable=false auf Audit-Feldern) vs SCRUM504_LastContact_System (editable=true) — 504 hatte Rebuilder-Zweitkontext; 560 hat KEINEN → ein PS, editable=true auf Audit-Feldern (Haus-Regel 505/550).
  - Layout Readonly behavior: Account-Account (Sales) Layout, Einträge SCRUM-416/417 (<behavior>Readonly</behavior> für systemmaintained Felder).
  - Report-Typ base Account + Spalten-Shape: reportTypes/SCRUM555_Referenzkonto.reportType-meta.xml; Report-Shape: reports/Sales/SCRUM555_Nie_angefragte_Referenzkunden.report-meta.xml (reportType-Referenz mit __c-Suffix, Columns Account$…, Checkbox-Filterwert 1, scope organization, timeFrameFilter Haus 532/555).
  - Standard-CRT AccountList kann Custom-Felder nicht exponieren: Kommentar im 555/557-reportType (gemessen 2026-12-23) → eigener CRT Pflicht.
  - Layouts: 4 Account-Layouts existieren (Account, Sales, Support, Marketing); 555/471-Präzedenz: Feld in ALLEN vier; Delta-Regel 468/469 (kein Org-Retrieve wholesale).
  - apiVersion: Haus-Field/PS/CRT/Report-XML-Dateien haben KEIN apiVersion-Element (tail-verifiziert); Apex cls-meta = 67.0 (555-Design, gemessen an DiscountApprovalService.cls-meta.xml).
  - Git-Identity des Checkouts = devops-agent → Commit zwingend mit git -c user.name='architect-agent' -c user.email='architect-agent@cline.de'.
- Transition-IDs SCRUM (live abgefragt): 21 = In Bearbeitung, 31 = In Überprüfung, 41 = Erledigt.
- Shared Checkout stand auf feature/SCRUM-424-first-response mit fremden Modified Files — nicht angefasst; eigene Arbeit in Worktree wt-560.
