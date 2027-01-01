# SCRUM-581 Notizen — gemessene Fakten (Architekt-Design-Runde, 1.1.2027)

- master 16dc515 = 580 gemergt (plus 93b62d5 = 584-Fix, davor 7a2cfc5 = 578).
- Result-GVS SCRUM578_Result (gemessen): NUR Passed und Failed — KEIN NoShow-Wert. No-Show = Attended__c=false (PO 25279: „attended or not"; Attended__c-Beschreibung gemessen: „teilgenommen ja/nein", Default false, Feld-Historie aktiv).
- Price__c-Beschreibung (gemessen): „SCRUM-574: Kurspreis pro Participant (Pflicht)." Currency precision 12 — Trainings-Umsatz platzbasiert (Preis × gebuchte Plätze).
- Fee_Amount__c-Beschreibung (gemessen): „Einmalig berechneter Betrag: 0 bei Company/Substitution, sonst Base_Price x Prozent/100 (Scale 2). Wird von Waiver NICHT genullt (Waived__c gate die Rechnung)." — Umsatz zählt nur Waived=false.
- Capacity__c-Beschreibung (gemessen): „SCRUM-574: Zahl der Place (Pflicht, >= 1 per Validierungsregel SCRUM574_Capacity_Rule). Aenderbar nur vor dem Termin (Guard G4)."
- Objektfelder gemessen: Course_Date (Capacity, Course, Date, Decision, Location_Type, Min_Participants, Results_Closed, Trainer, Viability_Notified); Course (Price, Program_Owner, Qualification_Never_Expires, Qualification_Valid_Months, Title); Booking (Cancellation_Reason, Contact, Course_Date, Rebooking_Of, Requested_At, Status); Course_Attendance (Attended, Contact, Corrected_At/By/Reason, Course_Date, Is_Migrated, Recorded_At/By, Result); Cancellation_Fee (Base_Price, Booking, Calculated_At, Cancellation_Reason, Course_Date, Fee_Amount, Policy_4, Remaining_Working_Days, Substitute_Booking, Waived, Waiver_Manager, Waiver_Reason).
- Haus-Report-Type-Praezedenz (gemessen, Repo reportTypes/): SCRUM550_Monatsreport_Servicestunden plus 10 weitere (SCRUM521_Schluesselkunden_Gruppen, SCRUM527_Forecast_Vs_Actual, SCRUM417_OpportunityHistory u. a.) — Monatsreport via Standard-Report-Type ist Haus-konform ABER Einzelfamilie; 581 spannt 4 Familien → Controller plus LWC (ADR im Design-Doc).
- AppPage-FlexiPage-Praezedenz (gemessen): Meine_Einsaetze_AppPage im Repo.
- LWC-Naming-Praezedenz (gemessen): accountQualificationOverview (580, camelCase-Bundle-Verzeichnis).
- PS-Serie Training (gemessen): SCRUM574_Training_Management (Beschreibung: „Programmleitung: CRUD Kurs-Objekte... Qualification read+viewAll, Attendance-Korrektur edit, Results_Closed read/edit"), 574_Viewer, 575_Booking_Staff/Viewer, 576_Fee_Management/Viewer, 577_Viability_Control, 578_Training_Results.
- PO 25214 (Anforderungen, wörtlich-Kern): Report-Read management only — „not sales, not trainers" (Gebühren betraege business confidential per 576; No-Qualified-Staff-Liste toucht Qualifikationsdaten); Report-Definition admin-editable only; Sharing management-level, keine kundenseitige Sharing; Datenklassifikation: Aggregate kommerzieller Daten, Kundenliste account-level, keine individuelle PII.
- PO 25279 (Carry-over): (1) Ruling 25265(b) — Gap-Denominator = Modelle MIT Historie, gilt auch fuer die Monats-Liste; (2) Report aggregiert nur bestehende Daten — Fill Rate aus 575-Buchungen vs 574-Kapazitaet, No-Show aus 578 (attended or not), Trainings-Umsatz aus 576-Gebühren-Records und Kurspreisen — keine separate Speicherung individueller Ergebnisse; (3) Zugang per 25214, Gebuehrgrenze 25224, Definition admin-editable; (4) 580-Expiration-Batch plus 577-Viability-Batch = Haus-Muster fuer geplante Monats-Aggregate FALLS Scheduler-Route gewählt wird (im Design NICHT gewählt — ADR).
- Dependencies (25279): 575, 576, 577, 578 alle gemergt und im Release-Buendel.
- Scan-Lektion aus der 580-Runde ANGEWANDT: breiter Nicht-Latein-Scan (CJK, Kyrillisch, Griechisch, Arabisch, Hebräisch...) vor Commit/Posting — in 580 hatte ein CJK-only-Scan ein kyrillisches Wort im Goal-Abschnitt verpasst; zusaetzlich enthaelt der Developer-Kommentar 25274 ein CJK-Wort (nicht mein Kommentar, nicht editiert — Sinn klar). Regel: breiter Scan ueber alle Bodies/Docs.
- Worktree: /home/fino/Desktop/SoftwareProjects/Salesforce/wt-581, Branch feature/SCRUM-581-monthly-training-report von origin/master 16dc515.
## GEMESSE Deploy-Compiler-Fakten (SCRUM-581 Build-Runde, 1.1.2027)

- **Capacity__c ist `double` (precision 3, scale 0)** — KEIN Integer (gemessen via sobject describe). Fill-Rate-Rechnung in Decimal.
- **PermissionSet.DeveloperName ist in dieser Org NICHT SOQL-abfragbar** ("No such column 'DeveloperName' on entity 'PermissionSet'") — `PermissionSet.Name` funktioniert (PSA-Readback 368 Zeilen gemessen). Gate-Query: `PermissionSet.Name = 'SCRUM581_Management_Report'`.
- **`SELECT COUNT() cnt` mit Alias bricht den Deploy-Compiler** ("Extra 'FROM', at 'cnt'") — COUNT ohne Alias verwenden.
- **SUM-Query wird vom Compiler als `List<AggregateResult>` typisiert** — Direktzuweisung an Decimal illegal; Extraktion ueber `expr0` (feeAr[0].get('expr0')).
- **GROUP BY + `WITH SYSTEM_MODE` wird vom Compiler nicht als statische SOQL erkannt** (Parse-Fehler GROUP/BY/WITH) — dynamic SOQL via `Database.query(String)` mit `WITH SYSTEM_MODE` im String funktioniert (580-Haus-Muster: String.valueOf(date) + Bind-Alternative).
- **COUNT() mit SYSTEM_MODE ist skalar typisiert** (Integer) — Direktzuweisung an Integer ok.
- **Ternary mit gemischten Typen** (z. B. `map.get(key) : 0` mit Decimal-Map) — expliziter Cast noetig ("Illegal assignment from Decimal to Integer").
- **Required fieldPermissions verboten** (Status__c, Capacity__c, Date__c, Price__c) — Write-Gate blockt die PS ohne diese Einträge; sie sind immer sichtbar.
- Bind-Ausdruck `:UserInfo.getUserId()` ungültig — lokale Variable zuerst verwenden.

## Zweite Mess-Runde (Test-Suite, 1.1.2027) — CRITICAL FAKTEN

- **SYSTEM_MODE unter runAs im TEST-KONTEXT**: bei Private OWD (Qualification__c) sieht eine
  SYSTEM_MODE-Query unter runAs(U) nur Zeilen, die U ueber normales Sharing sieht — der
  Fixture-Creator muss der Controller-User sein (580-Haus-Form: Fixture IM runAs-Block des
  Controllers). Gemessen: Fixture unter runAs(running) + Controller unter runAs(mgmt) ->
  0 Zeilen; Fixture unter runAs(mgmt) -> 3 Zeilen, Gap-Logik gruen. In der PRODUKTIONS-RUNTIME
  umgeht SYSTEM_MODE die Sharing (580 live verifiziert) — der Befund ist test-kontext-only.
- **Dynamische SOQL**: `COUNT()` ist zur Laufzeit ungültig ("unexpected token: 'COUNT()'") —
  `COUNT(Id)` verwenden. `WITH SYSTEM_MODE` wird von Database.query abgelehnt
  ("unexpected token: 'WITH'"). Booking-OWD ReadWrite -> User-Mode aquivalent zum System-Mode.
- **Statische SOQL mit GROUP BY + WITH SYSTEM_MODE parst dieser Org-Compiler NICHT**
  (Probe Tmp581G: 14 Parse-Fehler) — auch ohne Alias.
- **PermissionSet.DeveloperName nicht SOQL-abfragbar** in dieser Org — PermissionSet.Name.
- **Capacity__c ist double** (precision 3, scale 0) — Fill-Rate in Decimal.
- **Cancellation_Fee__c**: Booking__c required; ValRule SCRUM576_Waiver_Reason_Rule:
  Waived__c=true erfordert Waiver_Reason__c (Test-Fixtur muss Grund setzen).
- **Apex-Sprachfakten**: `end` reserviert; Date.toStartMonth() existiert NICHT;
  `:UserInfo.getUserId()` kein gueltiger Bind (lokale Variable); Integer-Literal 0 an Decimal
  nur als Decimal.valueOf(0); Ternary mit gemischten Typen braucht expliziten Cast.
- **LWC**: Index-Keys (for:index) verboten (LWC1065) — feldbasierte rowKeys via JS-Anreicherung.
- **PS-Description max 255** ("data value too large").
- **Finale Suite: 8/8 Pass, TrainingReportController 92 % Coverage.**
