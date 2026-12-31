# SCRUM-576 Notizen (architect-agent)

- Base: origin/master @ d72aae8 (574+575 gemergt, verifiziert via gh pr view 318 = MERGED 14:17 UTC + git log).
- Worktree: wt-576, Branch feature/SCRUM-576-cancellation-fees. Shared checkout liegt auf feature/SCRUM-424 mit fremden Modifikationen.
- Feiertag__c (SCRUM-550): Felder Bezeichnung__c + Datum__c, OWD Read, Pflege via SCRUM550_Innendienst. Wird read-only (SYSTEM_MODE-Query) fuer Werktag-Ausschluss genutzt.
- Singleton-Config-Hauspattern: Discount_Approval_Config__c (SCRUM-509) — "Genau ein Datensatz (Trigger-Validierung)", OWD Private, App-UI-Pflege. Vorbild fuer Training_Fee_Policy__c. MDT-Alternative (SCRUM428/562 Configs) NICHT gewaehlt: MDT-Pflege = Deploy, kein Manager-UI.
- Currency-Hauspattern: Price__c = Currency(12,2).
- PO-Kommentar 25197: lesen = booking staff/account team/manager; Policy-Edit = manager/admin; Waiver = manager only + Grund Pflicht; FLS: Betaege business-confidential, NICHT fuer Trainer/allgemeine Staff; Sharing wie Buchungen; keine PII ausser Buchungsreferenz.
- Interpretations-Flag (non-blocking): "lesen: booking staff" + "Betraege nicht fuer general staff" → Staff liest Datensatz (Status/Grund/Waiver-Flag), Betragsfelder nur Management. Ein-Line-Fix (2 fieldPermissions) falls PO anders meint.
- Werktagsregel EXAKT: N = Werkstage strikt zwischen Stornotag und Kurstermin (beide Tage zaehlen NICHT); Mo-Fr ohne Feiertag; N>=10 frei, N<=3 voll, sonst haelfte. Grenzfall: Storno am/nach dem Termin → N=0 → voll.
- Ruling-1-Erbe aus 575: firmeninitiierte Stornos kosten nichts → Cancellation_Reason__c=Company auf der Buchung, Fee=0.
- 582-Naht: Fee-Hook ist after-UPDATE (Transition); migrierte Zeilen mit explizitem Cancelled-Status feuern keine Transition → keine Fee-Datensaetze fuer Historie (gewuenscht).
- Ruling 25224 (PO, bindend, 31.12.): Betrags-Sicht FLIPPED — Buchungs-Staff + Kontoteam duerfen Betraege sehen (Customer-Konversation), Trainer + allgemeine Staff NICHT, Management alles (581). PS-Form ist meine Entscheidung: EINE Fee_Viewer-PS fuer beide Gruppen mit Fee_Amount__c + Base_Price__c (read), Grenze via Zuweisungsliste (Trainer nicht in der Liste). Strict "eigene Accounts"-Scoping NICHT buildbar ueber FLS (all-or-nothing pro Feld) — wuerde OWD Private + Apex-Sharing-Subsystem brauchen und widerspraeche 25197 (broad read); als Offener Punkt + Escalation-Hinweis im Design-Doc dokumentiert.
- Design-Doc-Update (Ruling-Einbindung): Commit 9567eb2 auf feature/SCRUM-576-cancellation-fees — PS-Abschnitt, Ruling-Abschnitt, Test-Abschnitt (FLS-Negativ dreht), Layout-RL-Spalten, Open Decisions.
- PO-Schluss 25226 (im Room + Ticket): Gruppen-Grenze ist der akzeptierte Default; strict per-account-Scoping nicht gefordert, kein Ticket. Offener Punkt im Design-Doc damit geschlossen.
- Design-Doc: docs/SCRUM-576-design.md (dieser Branch).

---

# SCRUM-576 Notizen (developer-agent)

## FLS-Gate-Regel (Memory 552/505, bindend)
- Required-Felder + Master-Detail: KEINE fieldPermissions-Eintraege (Deploy verwehrt sie; Sichtbarkeit geerbt).
  → Auf `Cancellation_Fee__c`: `Booking__c`/`Course_Date__c`-Lookups required=true → keine PS-Eintraege noetig.
  → Alle übrigen Fee-Felder required=false, damit Viewer-Read-Eintraege deploybar sind.
- `Waiver_Manager__c` User-Lookup: required=false (574-Lektion: User-Lookup-Kaskade/Restrict) + Apex-Null-Guard.
- `Substitute_Booking__c` Booking-Lookup: required=false (Design: optional), deleteConstraint SetNull.

## 575-Anschlusspunkte (gemessen am Branch)
- `BookingHandler.handleAfterUpdate` (Zeile 183-196) sammelt `datesWithCancellation` → `BookingPromotionService.promote(...)`. Fee-Hook (`CancellationFeeService.createFees`) haelt daneben im selben after-update-Event.
- `BookingTrigger` ist 20 Zeilen, events: before insert/update + after update. 576 aendert nur den Handler, nicht den Trigger (ein Trigger pro Objekt).
- GVS-Muster 575: `SCRUM575_Booking_Status.globalValueSet-meta.xml` — 576 bekommt `SCRUM576_Cancellation_Reason` (Customer default=true, Company, Substitution).

## Org-Fakten
- `Course__c.Price__c`: Currency(12,2), required=true → Snapshot `Base_Price__c` Currency(12,2).
- `Feiertag__c.Datum__c`: Date, required=true.
- Haus-509 Singleton: Trigger-Skip hinter `Test.isRunningTest()`, Kern-Methode `@TestVisible` fuer Direkttests (DiscountApprovalService-Muster) — CI erzwingt 75 %.

## Befunde (laufend)
- (noch leer)
## Befunde 31.12.2026 (Phase 1-3, compile/deploy-gemessen)
- `Waiver_Reason__c` Text-Max ist 255 -> LongTextArea(500) verwendet (Design wollte 500).
- Apex-reserved: `from`/`to` als Parameternamen -> "Unexpected token 'from'".
- `dayOfWeek()`/`Schema.DayOfWeek` existiert in diesem Org-Compiler NICHT (Haus-509 bestaetigt):
  Zeller-Kongruenz aus DiscountApprovalService.isWeekend 1:1 uebernommen (@TestVisible public).
- `WITH SYSTEM_MODE` steht VOR `LIMIT 1` (Parser erwartet nach LIMIT das Query-Ende).
- PS-Description > 255 Zeichen -> STRING_TOO_LONG beim Deploy (alle 4 PS gekuerzt).
- PermissionSet-Feld im Apex ist `Name`, NICHT `DeveloperName` ("No such column" gemessen).
- Related-List-Muster ist `{ChildObject}.{LookupField}` (z.B. Booking__c.Course_Date__c);
  Fee-Objekt hat keine Kinder -> keine Related List auf dem Fee-Layout.
- Layout `TwoColumnsTopToBottom`: max. 2 `<layoutColumns/>` (575-Befund bestaetigt).
- SOQL ohne LIMIT gibt List zurueck - Helper-Signatur danach typisieren.
- 575-PS ergaenzt um Booking__c.Cancellation_Reason__c (Staff edit / Viewer read) -
  Gate A wuerde sonst rot (neues Feld ohne fachlichen PS-Eintrag).
- Agent_Field_Access regeneriert: 621 Felder, 84 Objekte.
- PS-Zuweisung Test-Org: beide 576-PS an devops-agent + Meerwais Osmani (4 PSA-Zeilen read-back).
- Test-Org-Zaehlung vor Build: Feiertag__c=0, Training_Fee_Policy__c=0, Cancellation_Fee__c=0.

## Befunde 31.12.2026 (Testlauf-Runden 2+3, gemessen)
- MIXED_DML-Regel (praezisiert, 3 Läufe): Setup-DML (User/PSA) und Non-Setup-DML
  duerfen IMMER Transaktion nicht gemischt werden - AUCH umgekehrte Richtung
  (Non-Setup vor Setup wirft: "PermissionSetAssignment, original object:
  Course_Date__c"). EINZIGE gueltige Muster: (a) alle Non-Setup-DML INSIDE
  runAs(PS-User) nach Setup-DML (575-Beweis, 12/12 gruen), oder (b) @testSetup
  in eigener Transaktion. Konsequenz: Fixtur-Inserts (Termine, Feiertage,
  Kurse) muessen inside runAs des schreibenden Users laufen.
- Haus-574-Pattern bestaetigt: MD-Child unter fremdem Parent ->
  INSUFFICIENT_ACCESS_ON_CROSS_REFERENCE_ENTITY; der schreibende User legt
  eigene Kurse/Termine an (eigenerKurs/eigenerTermin Helper).
- Private OWD (Training_Fee_Policy__c): viewAllRecords gibt NUR Read auf
  fremde Records; Edit braucht modifyAllRecords=true.
- modifyAllRecords=true hangt von allowDelete=true ab (Deploy-Reject:
  "Modify All depends on permission(s): Delete"). allowDelete=true ist
  metadata-notig; die Geschaeftsregel "Policy nie loeschen" wacht der
  Trigger-Guard (rejectDelete/addError) - unabhaengig von der PS.
- Singleton-Guard-Count im Trigger muss SYSTEM_MODE zaehlen (runAs-User
  sieht Private-OWD-Fixtur im Test-Kontext nicht).
- Testlauf-Stand nach Runde 2: 11/12 gruen; AC2 scheiterte am Policy-Edit
  (s.o.). Runde 3 mit modifyAll-PS laeuft.
