# SCRUM-545 Notizen (Tester)

## Fakten
- Ticket: Testen / tester-agent (passt). PR #291, Head f606c625, Branch feature/SCRUM-545-credit-limit.
- Worktree: ../wt-545 (Sibling vom Shared Checkout, auf 545-Branch).
- Org: Test-Org (Alias "Test-Org"), User devops-agent@cline.test.
- Architect-Fokus: (1) Field-History-UI nach Limit-Wechsel (FHT-Flag-Readback-Lücke),
  (2) ListView-UI/E2E AC7, (3) AC5 negativ gegen User ohne PS, (4) beide UIs prüfen.
- Merge-Gate rot wegen vorbestehendem Flexipage-Defekt (objects/Account/flexiPages) — User-Entscheidung, nicht dieses Ticket.

## AC-Liste (8)
1. Account ohne Limit → "unbeschränkt", Abschluss ohne Freigabe möglich
2. Limit 100k/Saldo 60k, Opp > 40k Won → blockiert mit exakter Meldung
3. Freigabe gesetzt → Abschluss trotz Überschreitung möglich
4. Betrag nach Freigabe erhöht → Freigabe invalidiert, blockiert bis Re-Freigabe
5. Sales: alle Credit-Werte lesbar, nicht änderbar; Freigabe-Kennzeichen read-only
6. Limit-Änderung historisiert (wer/wann/alt/neu)
7. Finance-Liste: genau die offenen späten Deals mit Überschreitung, 5 Spalten
8. Bestandsschutz: bereits gewonne/abgeschlossene Deals nicht betroffen

## Developer-Claims (nachzufahren, nicht vertrauen)
- SCRUM545CreditGateTest 7/7, SCRUM545CreditFlsTest 3/3 (21:20 UTC, seine Messung)
- FHT: FieldDefinition.IsFieldHistoryTracked=true BEIDE Felder (Tooling) — Architect bekam 0 Zeilen, Lücke offen
- PS-Zuweisung: beide PS an devops-agent (005WU000017tEKLYA2) + meerwais (005WU000017tBhRYAU), 4 PSA-Zeilen

## Artefakte im Branch
- VR Credit_Limit_Gate: AND(Won, OR(ISNEW,ISCHANGED(Stage)), Limit nicht leer, AMOUNT > Limit-Saldo, OR(nicht freigegeben, Snapshot leer, AMOUNT > Snapshot)); Meldung "Der Betrag überschreitet den verfügbaren Kredit. Finance muss das Angebot freigeben."
- Trigger OpportunityCreditApprovalTrigger + CreditApprovalHandler: Snapshot Credit_Approved_Amount__c = Amount bei false→true
- ListView Kreditueberschreitende_Chancen: Spalten NAME, ACCOUNT.NAME, CORE.USERS.ALIAS, AMOUNT, Available_Credit_Display__c, Credit_Difference__c; Filter Stage in (Proposal/Price Quote, Negotiation/Review) + Credit_Difference__c > 0; filterScope Everything
- PS: SCRUM545_Finance_Credit (4 Edit), SCRUM545_Sales_Credit_Read (alles nur Read)

## E2E-Plan
- Spec: tests/e2e/SCRUM-545-credit.spec.ts (Name nach Ticket, nicht nach Pattern)
- AC7: /lightning/o/Opportunity/list?filterName=Kreditueberschreitende_Chancen — Grid-Pattern SCRUM-541 (row 0 = Header, gridcell N = Spalte N+1, th Höhe 0 → toHaveCount + Sort-Button, "Select N items" aus ariaSnapshot, max 14 Zeilen)
- AC6: Fixture-Account anlegen (Apex), Limit ändern, Field-History-Related-List lesen (Wer/Wann/Alt/Neu)
- AC2-UI: Fixture-Opp Stage → Closed Won → Fehlermeldung-Toast mit exakter Wortlaut-Prüfung
- Fixtures: SCRUM545-E2E-* Namen, Anlegen via Apex-Anon, Sweep nach Lauf

## Status
- [ ] Apex-Tests selbst gefahren (GateTest, FlsTest je einzeln)
- [ ] Org-Feldcheck (6 Felder existieren) + FHT-Flag selbst gemessen
- [ ] AC6 Field-History-UI
- [ ] AC7 ListView-E2E
- [ ] AC2 Gate-Toast-E2E
- [ ] Coverage-Tabelle + Handoff