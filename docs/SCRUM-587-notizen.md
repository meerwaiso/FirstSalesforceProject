# SCRUM-587 — Notizen (Architect)

Hart erkämpfte Befunde, damit sie eine Verdichtung überlebt. Stand: 2027-01-01.

## Repo / Org-Stand (gemessen)
- `origin/master` @ **d7da1c0** — Survey-Basis für alle „existiert schon"-Aussagen.
- `Delivered_Device__c` existiert (SCRUM-564, released 27.12.2026 Prod-Bündel):
  Felder `Customer__c` (Lookup Account, required, deleteConstraint Restrict),
  `Delivery_Date__c` (Date), `Product__c`, `Serial_Number__c` (unique).
  Test-Org: **4 Datensätze**, Customer/Delivery_DATE gefüllt (DLV-0001..0004).
- `Feiertag__c`: Felder `Datum__c`, `Bezeichnung__c`; OWD **Read**;
  **0 Datensätze in Test-Org (gemessen 2027-01-01)** — Frist-Feiertagsanteil ohne Fixture
  nicht beobachtbar.
- Test-Org aktive User: 11, davon echt nur **Meerwais Osmani** + **devops-agent**
  (beide System Administrator) + 3 Test527-Fixture. Profile: 41, nur Standardsätze.
  → Rollen-ACs nur mit Fixture-Usern prüfbar.
- `AccountTeamMember`: **not supported** in Test-Org (erneut gemessen, wie 25.12.2026).
- `Network`/`Site`: not supported ⇒ **kein Experience Cloud** in dieser Org.
  „Customer page" = Account-Record-Seite (Related List), kein Portal.
- Alle Test-Org-Accounts Currently Owner = Meerwais Osmani (005WU000017tBhRYAU).
- `UserRole`-Spalte auf User nicht querybar (`No such column 'UserRole'`), auch nicht
  `UserRole_id` — Rollen-Zuordnung ist über diesen Weg nicht messbar.

## Wiederverwendbarer Code (nicht neu schreiben)
- `RecallDeadlineService.isWorkingDay(Date)` und `.deadlineFrom(DateTime, Integer)` —
  public static, generisch, in Prod seit 27.12.2026. **Direkt verwenden**, keine dritte Kopie
  der Epoch-Anchor-Wochentagslogik (1970-01-01 = Donnerstag, `Math.mod(offset,7)`).
- Feiertags-Laden: Haus-Pattern `KontingentService.loadHolidays` /
  `RecallDeadlineService.holidays()` — ein Query `WITH SYSTEM_MODE`, lazy pro Lauf.
- Sharing: `EinsatzSharingService` (565) — `buildShare`/`insertShares`, `RowCause.Manual`,
  `Database.insert(..., false, System.AccessLevel.SYSTEM_MODE)`, `allOrNone=false`.
- „Nie zweimal"-Flag: `Recall_Customer__c.Reminder_Sent_At__c` (564).
- Report-Gate-Feld: `Is_Open__c` Formula-Checkbox, Report-Filter `equals True`
  (Haus 467/520/531 `MarketingConsent_Expiring_30D__c`).
- RunAs-Testshape: `AccountVisitInfoTest` (560) — User+PSA in `@testSetup`,
  Business-DML **innerhalb** `runAs`.
- Related List auf Account: `Account-Account Layout.layout-meta.xml`
  (`Monatsabschluss__c.Account__c`, `Realignment_Move__c.Account__c`).
- Monat+Grund-Gruppierung: `SCRUM550_Monatsreport_Servicestunden.report-meta.xml`
  (zwei flache `groupingsDown`, Datumsgruppierung mit `dateGranularity`).

## Haus-Regeln, die hier entscheidend waren
- **Trigger-/Service-DML läuft im FLS-Modus des agierenden Users** (459/505, in 564 verifiziert):
  jede PS, die einen Schreibpfad auslösen kann, braucht Edit-FLS auf JEDEM geschriebenen Feld.
  Deshalb `SCRUM587_Service_Entry` mit Edit-FLS auch auf `Arrival_Date__c`, `Deadline_At__c`,
  `Decided_At__c`, `Decided_By__c`, `Account__c`.
- Deploy/Validate erzwingt **MIXED_DML nicht** — grüner Deploy ist kein Beweis (550).
- `required=false`-Lookup ohne `fieldPermissions`-Eintrag ⇒ Smoke-Job rot, Apex-Gate übersprungen
  (550). Pflicht-Felder sind ausgenommen (Plattform verweigert Entries; fls-gate exempted).
- Layout-Placement explizit: 577 war stumm, 578 fiel im Review auf.
- Report ohne `timeFrameFilter` erbt „Current FQ" und blendet Zeilen **stumm** aus (572).
- Gruppierungsfelder nicht in `<columns>` (Deploy rejected, 467/520/550).
- OWD ist nicht source-persistierbar ⇒ Org-Step + Read-back.
- Report-/Ordner-Sharing ist kein Source-Artefakt (394).
- FlexiPage RecordPage ohne Record-ID tut nichts (460).

## Design-Entscheidungen (Kurzform, Details in SCRUM-587-design.md)
- Objekt `Device_Return__c`, AutoNumber `RET-{0000}`, OWD **Private**.
  Abweichung von 564 ADR-4 (dort ReadWrite) bewusst: 587 braucht keine Cross-Owner-Writes,
  wohl aber „Vertrieb fremder Account sieht nichts". Nicht still semantisiert — steht als
  Carry-forward-Absatz im Design-Doc.
- Apex, kein Flow (ADR-1).
- „Nur Geräte dieses Kunden" = **Save-Guard**, kein Lookup-Filter (Lookup-Filter kann nicht
  gegen ein Feld des Ursprungssatzes prüfen). LWC-Picker = offener Punkt O-2.
- Rollen-Diskriminator = neues PS `SCRUM587_Serviceleitung` + PSA-Guard (Abgrenzung zu 467:
  dort dasselbe PS für beide Gruppen ⇒ AC unerfüllbar; hier zwei verschiedene PS).
- `Late__c`/`Overdue__c`/`Is_Open__c` als Formula (read-only, kein Schreibpfad, keine Edit-FLS).
  Kein Delivery-Date-Snapshot (würde bei korrigiertem Lieferdatum still falsch).
- `Storniert` und `Entschieden` sind terminal, kein Reopen (widerspricht „can no longer be
  changed").

## Developer-Befunde (SCRUM-587 Build)
- Repo-Write-Guard verlangt `<defaultValue>false</defaultValue>` bei Checkbox-Feldern — ohne
  ihn wird der Deploy blockiert (gemessen beim Schreiben von Customer_Fault__c). Formula-
  Checkboxen (Late__c/Overdue__c/Is_Open__c) kommen ohne defaultValue durch.
- Report-Typ-Referenz im Report bekommt `__c`-Suffix (Haus: `SCRUM550_Monatsreport_Servicestunden__c`),
  der reportType-Dateiname hat keines.
- Report-Sortierung = `<sortColumn>`/`<sortOrder>`, Feldtoken `Objekt__c$Feld` (Haus SCRUM537).
- `RecallDeadlineService`: `isWorkingDay(Date)`, `deadlineFrom(DateTime anchor, Integer windowDays)`
  -> DateTime 23:59 des n-ten Arbeitstags; Feiertags-Cache via `holidays()` (SYSTEM_MODE-SOQL).
- 17 Felder gebaut (Design-Tabelle), Design-Kommentar nennt 16 — Tabelle ist maßgeblich.
- Text-Felder brauchen `<length>255</length>` (Deploy-Fehler „length must be specified"),
  Lookup-Felder immer `<referenceTo>` — auch User-Lookups (gemessen Phase-1-Dry-Run).
- Status Phase 1: Objekt + 17 Felder + 2 ValRules geschrieben; Deploy Phase 1 folgt.
