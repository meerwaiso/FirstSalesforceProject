# SCRUM-531 Notizen (Architect)

## Org-Messungen (Test-Org, 2026-12-15, sf CLI)
- Contact gesamt: **696** Datensätze
- `NewsletterConsent__c = true`: **4** Kontakte — alle 4 mit `ConsentDate__c != null`
- `SCRUM359_NewsletterConsent` PS zugewiesen an: nur **devops-agent** (1 Zeile)
- Org-Contact-Felder: 88, davon consent-relevant nur ConsentDate__c + NewsletterConsent__c.
  Keine Kollision mit MarketingConsentStatus__c / MarketingConsentDate__c / MarketingConsentSource__c / MarketingConsentExpiresOn__c
- CustomField-Tooling-Query Contact + '%Consent%': nur ConsentDate, NewsletterConsent (DeveloperName ohne __c — bekannt)
- CustomObject LIKE '%Consent%/%Trace%/%Log%': 0 → kein wiederverwendbares Log-Objekt

## Report-Analytik (verifiziert via `sf api request rest /services/data/v62.0/analytics/reportTypes`)
- ReportType Contact: **ContactList** (Label "Contacts & Accounts")
- Contact-Owner-Spalte: **CONTACT_OWNER** (fullyQualifiedName Contact.Owner.Name, string, filterable, bucketable)
  — NICHT OWNER_FULL_NAME (das ist Account.Owner.Name!)
- scopeInfo-Werte: my | user | team | organization | scopingRule → `<scope>organization</scope>` für "alle Kontakte"
- groupingsDown FLAT: `<groupingsDown><field>CONTACT_OWNER</field><sortOrder>Asc</sortOrder></groupingsDown>`

## Repo (origin/master b0932be)
- Layout "Contact-Contact Layout": Section 1 "Contact Information" (TwoColumnsTopToBottom) enthält
  NewsletterConsent__c (Zeile 41) und ConsentDate__c (Zeile 83) — AC9-Konvention: neue Felder in dieselbe Section
- House-PS-Tripel: _Read / _Write / _System (z.B. SCRUM453_ContactLeft_*, SCRUM487_*)
- Log-Objekt-Pattern: SalesDepartureHandover__c (Lookup-basiert, _Read-PS + _System-PS)
- Trigger-Hausmuster: eine .trigger-Datei + Handler-Klasse
- Reports-Ordner existieren: Sales/, Service/ → neu: Marketing/

## Befehle
- describe: `sf sobject describe -s Contact` (NICHT --s-object)
- Worktree: /home/fino/Desktop/SoftwareProjects/Salesforce/scr531-wt, Branch feature/SCRUM-531-marketing-consent (ab b0932be)
