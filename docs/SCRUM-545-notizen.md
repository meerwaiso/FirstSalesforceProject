# SCRUM-545 Notizen (Architect)

## Stand
- Survey: `origin/master` @ `33de303` (git fetch 2026-12-19).
- User-Entscheidung (Telegram, 2026-12-19): späte Phase = **Proposal/Price Quote + Negotiation/Review**.

## Org-Messungen (Test-Org, 2026-12-19)
- StageName-Picklist (10 Werte): Prospecting, Qualification, Needs Analysis, Value Proposition,
  Id. Decision Makers, Perception Analysis, Proposal/Price Quote, Negotiation/Review, Closed Won, Closed Lost.
- Keine Kredit-/Credit-Felder vorhanden (FieldDefinition LIKE '%Kredit%' = 0 Zeilen).
- Opportunity-VR-Ordner existiert bereits (8 VRs, u. a. `No_Won_Without_Approval` — SCRUM-445/509,
  deaktiviert, Gate ging zu Apex WEGEN Config-Objekten; unser Gate braucht KEINE Config-Objekte → VR taugt).
- 6 Opportunity-ListViews in master (Haus-Pattern), u. a. `Hochwertige_Chancen`.

## Shape-Probes (check-only validate, Jobs auf Test-Org)
- **Grün (final): Job `0AfWU00000e4f5Z0AQ`** — alle 10 Komponenten (Account-Felder, Account-Object-Meta,
  4 Opportunity-Felder, VR, ListView). Shapes liegen temporär unter
  `~/.hermes/profiles/architect-agent/cache/scratch/shape545/` (nicht committet — Developer baut sie neu).
- Befund 1: Checkbox-Feld nimmt `<defaultValue>` — `<default>` → Parse-Fehler "Element default invalid".
- Befund 2: ListView-Filter-Operation muss `greaterThan` sein — `greater` → "not a valid value for enum FilterOperation".
- Befund 3: `sf project deploy validate --test-level NoTestRun` wird abgelehnt (nur RunAllTestsInOrg/
  RunLocalTests/RunSpecifiedTests/RunRelevantTests). Shape-Probe läuft mit
  `--test-level RunSpecifiedTests --tests SCRUM999NonExistent --async` + `deploy report --job-id`.
- Befund 4: Cross-Object-Formeln Opportunity→Account (`Account.Credit_Limit__c`) validieren — auch in VR.
- Befund 5: `Account.object-meta.xml` mit nur `<enableHistory>true</enableHistory>` deployt auf Standard-Object.
- Befund 6: Text-Formulafeld ohne `<length>` validiert (Haus-Lehre SCRUM-394 bestätigt).
- Befund 7: Shape-Probe braucht eigenes SFDX-Projekt (`sfdx-project.json`) — Source-Dir ohne Projekt →
  "does not contain a valid Salesforce DX project".

## Haus-Patterns (zitiert aus origin/master @ 33de303)
- Snapshot-Muster: `Approved_Discount_Value__c` (SCRUM-445) — "System-set on the Approved transition,
  read-only everywhere"; Validierung gegen überschrittenen Snapshot → Freigabe ungültig.
- FLS-Write-Pfad: house 459/505 — Trigger-DML läuft im FLS-Modus des agierenden Users →
  Finance-PS braucht Edit auf das vom Trigger geschriebene Snapshot-Feld.
- FHT in Apex-Tests nicht assertbar: `FieldHistoryArchive` INVALID_TYPE / nicht abfragbar (SCRUM-544/449)
  → Verifikation via CLI/UI (Field-History-Related-List) + Setup-Readback.
- ListViews: `Eskalierte_Faelle` / `Hochwertige_Chancen` (Tokens OPPORTUNITY.NAME, ACCOUNT.NAME,
  CORE.USERS.ALIAS; Multi-Wert-Filter `equals` mit Komma).
- Layouts: niemals org-retrieved Layout committen (house 468/469) — Branch-Datei = Master + Delta.
