# SCRUM-537 Notizen (Architect-Recherche, 17.12.2026)

Alle Werte gegen Test-Org (Alias `Test-Org`) und `origin/master` @ 8528848 gemessen.

## Org-Datenlage (gemessen)
- Campaign: **4 Datensätze**, StartDates 2019-10-20 / 2019-12-15 / 2020-02-09 / 2020-05-24
  → **0 Kampagnen mit StartDate im Jahr 2026** → Report-AC ("laufendes Jahr") ist zum
  Go-Live eine 0-Reihen-Zero-Row-Frage: nur mit Fixtures testbar (Zero-Record-Regel).
- Kosten: 2 Kampagnen mit ActualCost (23500/25000 = unter Budget; **11400/10000 = ÜBER
  Budget** — "GC Product Webinar - Jan 7, 2002"), 2 mit nur BudgetedCost (50000, 10000).
- CampaignMember: **0**. Opportunity mit CampaignId: **0**. Won-Revenue aus Kampagnen: null.
  Lead IsConverted=TRUE: 1 (ohne Kampagnenbezug — es gibt kein Kampagnen-Feld am Lead).
- Standard-Felder an Campaign existieren: BudgetedCost, ActualCost, ExpectedRevenue,
  NumberOfLeads, NumberOfConvertedLeads, AmountAllOpportunities, AmountWonOpportunities
  (alle Currency/Int, **precision 18, scale 0** bei den Currency-Feldern). NumberOfLeads>0: 0.

## FLS-Diskriminator (gemessen, Profil-Metadata via Tooling)
- Test-Org hat nur Standardprofile; Sales-Proxy = **Standard Platform User** (SPU),
  Testbenutzer scr527.repa1/repb1/ManagerB (SPU). **Kein ViewAllData/ModifyAllData**
  (userPermissions-Liste des Profils ausgewertet) → FLS-Denial ist durchsetzbar.
- **SPU-Profil gewährt Campaign.BudgetedCost UND Campaign.ActualCost readable+EDITABLE**
  (21 Campaign-Feld-Einträge im Profil) → Standard-Kostenfelder können NICHT für Sales
  gesperrt werden ohne Profil-Edit (verboten) → **eigene Custom-Felder sind Pflicht**.
- SPU-Profil: **kein** Campaign-Object-Permission-Eintrag, **kein** Campaign.Name-Feld-Eintrag.
  Opportunity.CampaignId: readable+editable=true (gemessen). Lead: 22 Feld-Einträge,
  kein Lead-Object-Eintrag.
- SPU userPermissions: EmailSingle=true, TransactionalEmailSend=true → Mailversand ok.
- House-Pattern PS-Zuweisung: scr527-Benutzer tragen SCRUM529_*-PS (gemessen via
  PermissionSetAssignment) → Feature-PS werden an Testbenutzer zugewiesen.

## Plattform-Fakten
- **Lead hat KEIN CampaignId-Feld** (Describe: keine Felder mit 'ampaign'; nur LeadSource-
  Picklist). Kampagnen-Zuordnung von Leads läuft über CampaignMember (0 Datensätze!)
  → Design entscheidet: eigenes Lookup `Lead.Campaign__c`.
- Opportunity.CampaignId existiert (reference → Campaign) = "Primärquelle" des Deals. ✓
- Report-Typen (analytics/reportTypes, v62.0): Gruppe "Campaigns" enthält u.a.
  **CampaignList** (Label "Campaigns"), CampaignLead, OpportunityCampaign,
  CampaignWithCampaignMembers, CampaignInfluence. Detail-API:
  `/services/data/v62.0/analytics/report-types/CampaignList` → Spalten-Tokens z.B.
  `CAMPAIGN_NAME`; Custom-Felder erscheinen nach Deploy als `Campaign.<Field>__c`
  (House-Beleg SCRUM-529: `Account.Data_Quality_Score__c` in Columns UND sortColumn).
- Report-Sortierung IM Source: `<sortColumn>…</sortColumn><sortOrder>Desc</sortOrder>`
  (House-Beleg Kunden_Datenqualitaet.report-meta.xml, SCRUM-529).
- Report-Filter "laufendes Jahr": zwei Kandidaten (criteriaItems within THIS_YEAR vs.
  timeFrameFilter dateColumn=<START_DATE-Token> interval=INTERVAL_CURRENT); INTERVAL_CURRENT
  ist das Geschäftsjahres-Fenster — Fiscal-Year-Semantik der Org muss der Developer empirisch
  prüfen (Report ausführen, 2026-Kampagne muss erscheinen). Tokens NIEMALS raten.
- Layouts im Repo: Lead-Lead Layout existiert (Delta sicher); **kein Campaign-Layout im
  Repo** → Campaign-Layout/Page-Placement = Org-Schritt (kein Org-Retrieve committen,
  Haus-Regel 468/469: Drift-Gate).
- House-Rollup-Template: `OpenOpportunityRollupHandler` (SCRUM-416): Trigger → Handler →
  GROUP-BY-Vollrecompute → Write-nur-bei-Änderung → idempotent, heilt Umhängen.
  ABER: 416 rechnet SYNCHRON im Trigger; Haus-Lektion 459/505 misst, dass synchroner
  Trigger-DML im FLS-Kontext des acting Users läuft → hier:async (Queueable) für alle Feldschreibpfade.
- Mail-Pattern: SCRUM428CaseConfirmation (buildMessage pure/testbar, sendAll mit
  E-Mail-Limit-Check).
- Counter-Feld-House-Form (453/416): Number precision 6, scale 0, defaultValue 0,
  Description "system-maintained … von Hand nicht änderbar".

## Offene Klärpunkte (nicht blockierend)
- OWD(Campaign) ist per CLI nicht auslesbar → Org-Schritt S0 (Setup-Read-back Developer).
- Wer taggt Leads mit Kampagne (Prozessfrage) → PO.
- ROI-Definition (Gewinn/Kosten in %) und Over-Budget bei leerem Budget → ADR-Entwurf,
  PO kann vor Dev-Ende umstimmen.