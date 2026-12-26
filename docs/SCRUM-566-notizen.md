# SCRUM-566 — Notizen (Architect)

- Design-Doku: `docs/SCRUM-566-design.md`, Branch `feature/SCRUM-566-ersatzteile` (von origin/master @ a27ce8b).
- Describe-first-Messungen (26.12.2026, Test-Org + origin/master):
  - `Einsatz__c` existiert (SCRUM-565): Kunde__c, Techniker__c, Dringlichkeit__c (Dringlich/Normal),
    Status__c (Anfrage/Geplant/In_Einsatz/Abgeschlossen/Abgesagt/Zur_Neuplanung), Start_Zeitpunkt__c,
    Geloest__c. → D1: KEIN neues Minimalobjekt; Delta-Felder `Abschluss_Grund__c`, `Teile_Vollstaendig__c`.
  - `Einsatz_Geraet__c`: Einsatz__c + Geraet__c → `Delivered_Device__c` (Customer__c, Product__c→Product2, Serial_Number__c).
  - `Fabrikant__c` existiert (2 Records, nameField Text, ReadWrite) → als Hersteller-Lookup wiederverwenden.
  - `Product2`: 26 Records, Family alle null → keine Gerätetyp-Taxonomie → `Geraetetypen__c` als Text(255).
  - `Affected_Device__c.Status__c` = Open/Resolved (SCRUM-564-Basis für Rückruf-Warnung, nur lesend).
  - `Account.Wartungsvertrag__c` (Checkbox) existiert → D5-Momentaufnahme ohne neues Account-Feld.
  - Ersatzteil/Lager/Reservierung-Objekte: 0 Treffer (EntityDefinition %Ersatz%/%Bestand%/%Reservierung%/%Lager%, Test-Org) → Neubau.
  - Apex-apiVersion im Repo: 62.0 (`EinsatzHandler.cls-meta.xml`).
- org list: Aliase `Test-Org` (devops-agent@cline.test), `Prod-Org` (devops-agent@cline.de).
- Worktree: `.wt/scr566` (Shared-Checkout liegt auf feature/SCRUM-424 — nicht anfassen).
- Offene Org-Steps (nicht blockierend): Report-Level-Sharing, öffentliche Gruppen-Membership,
  PS-Zuweisung an devops-agent + Meerwais Osmani (Test-Org) bzw. Prod beim Release.

## Developer-Notizen (SCRUM-566)
- Worktree: /home/fino/wt-566 auf feature/SCRUM-566-ersatzteile (Branch vom Architect, Design ea4805f).
- Phase 1 (Objekte+Felder+ValRules+ListView) generiert via Scratch-Skript; Abweichung: Formula-Checkbox
  Ersatzteil__c.Stillbestand__c statt ListView-Filter `Letzte_Bewegung__c < TODAY-365 OR blank`
  (ListView-Meta kann kein ISBLANK/OR-blank) — im Handoff begründet.
- Org: Test-Org = devops-agent@cline.test (Connected). Prod-Org existiert, NICHT anfassen.
