# SCRUM-578 Design — Anwesenheitserfassung und Qualifikationsverwaltung

Story: Nach dem Kurstermin erfasst der zugewiesene Trainer pro Teilnehmer, wer
teilgenommen hat und wer bestanden hat. Ein Bestand verleiht die Qualifikation für die
Gerätemodelle des Kurses mit der Gültigkeit des Kurses (manche nie). Eine Nachbuchung
ergänzt die Historie, ohne Alte zu löschen. Ein Firmenwechsel hält die Qualifikation
bei der Person — der frühere Arbeitgeber sieht sie nicht mehr und zählt sie nicht mehr.
Zusätzlich (Addendum 31.12., verfeinert 25199): Anwesenheit als
teilgenommen/nicht-teilgenommen und bestanden/nicht-bestanden; getrennte Sichtbarkeit
(Vertrieb sieht Qualifikation plus Gültigkeit, nie Fehler/Nichtteilnahme); geschlossene
Termine nur durch den Programm-Owner mit Pflicht-Grund korrigierbar; Audit-Spur
(wer, was, wann, warum).

Verbindliche Build-Spec. Quellen: Ticket-Beschreibung + Addendum, PO 25199 (Sharing-
Anforderung: „sharing requirement, not just a field filter"; Employer-Wechsel muss dem
früheren Arbeitgeber den Zugriff entziehen — die Sharing-Mechanik ist meine
Entscheidung), PO 25212 (Addendum-Faltung), PO-Carry-over 25246 (575-PII-Gate am
Person-Lookup, 577-System-Flag-/Guard-Muster, 582-Migrationsnaht). Ist-Stand gemessen
auf origin/master 05fa2b2 (574+575+576+577 gemergt).

## Goal

Ein Termin-Teilnehmer-Record (Anwesenheit + Ergebnis) mit Trainer-Only-Erfassung vor
Close, Owner-Only-Korrektur nach Close mit Pflicht-Grund und Audit; systemerzeugte
Qualifikationen pro Gerätemodell mit Gültigkeit und Historie bei Nachbuchung; und
Sharing, das den Firmenwechsel vollzieht: die Qualifikation folgt der Person, der
frühere Arbeitgeber verliert den Zugriff.

## ADR: Apex statt Flow (Pflicht-Doku)

- Erfassungs-Guards (wer darf wann was ändern, Close-Terminal, Korrektur-Grund-
  Pflicht) sind Trigger-/Handler-Logik mit Personen-Gate — das 577-Haus-Muster
  (DateDecisionGuard ist jetzt das Haus-Beispiel für Decision-Feld-Lebenszyklus,
  Carry-over 25246 wörtlich).
- Die Qualifikations-Erzeugung aus einem Bestand ist ein System-Schreibpfad mit
  Sharing-Nebenwirkung (Share-Zeilen) — Apex nach dem 577-Kaskaden-Vorbild. Flows
  haben hier wiederholt Deploy-/Schema-Probleme verursacht (House-Regel).
- Der Employer-Change-Re-Share ist ein nightly Reconciliation-Batch (Begründung unten
  bei Sharing) — Batch-Logik, kein Flow.
- Kein Flow-Artefakt; apiVersion-Konvention entfällt.

## Komponenten

- **Course_Attendance__c** (neu, OWD ReadWrite wie Booking__c — Haus-Präzedenz):
  Record pro Teilnehmer und Termin, Master-Detail auf Course_Date__c (required —
  der Termin ist die Existenzbedingung; 574-Regel „Kündigung ist ein Status, nie ein
  Löschen" macht Cascade-Delete unkritisch). Felder:
  - Contact__c (Lookup(Contact), **required=false + Apex-Null-Guard** — das
    575-PII-Gate-Muster aus 25246 wörtlich: required-Felder verweigern
    fieldPermissions (SCRUM-505 Messung), Personen-Identität sitzt hinter der
    Contact-FLS).
  - Attended__c (Checkbox, required) — teilgenommen ja/nein.
  - Result__c (Picklist, restricted GVS **SCRUM578_Result**: Passed/Failed) — nur
    interpretierbar wenn attended.
  - **VR SCRUM578_Result_Rule**: `AND(Result__c = 'Passed', NOT(Attended__c))` →
    Fehler (bestanden ohne Teilnahme ist ein Widersinn, wie min>capacity in 574).
  - Recorded_By__c/Recorded_At__c (System, beim Insert gesetzt), Corrected_By__c/
    Corrected_At__c/Correction_Reason__c (Korrektur-Stempel, System beim Update
    nach Close), Is_Migrated__c (Checkbox, System — 582-Naht).
  - **Kein gespeichertes Course__c** — der Kurs ist über die MD-Kette
    (Course_Date__r.Course__c) joined; ein Rollup-Feld wäre Pflegekosten ohne
    Abfragebedarf.
  - **Audit (Addendum: „field history tracking or equivalent")**: Field-History-
    Tracking auf Attended__c, Result__c und Correction_Reason__c — gemessene
    Metadata-Form: objektweites enableHistory (object-meta) plus trackHistory auf
    den Feldern (field-meta, ist überall false stehend); Developer verifiziert die
    exakte Form beim Deploy (Shape-Oracle). Die Korrektur-Stempel-Felder sind
    zusätzlich die „equivalent"-Ebene: wer/wann/warum direkt am Record lesbar.
- **Qualification__c** (neu, OWD **Private** — siehe Sharing-Abschnitt): Contact__c
  (required=false + Guard wie oben), Device_Model__c (Lookup(**Product2**) —
  gemessen: Course_Device_Model__c.Product__c referenziert Product2), Course__c
  (Quelle, System), Attendance__c (Lookup, System — Ursprungspfad), Valid_From__c
  (Date, System: Erfassungsdatum), Valid_Until__c (Date, System: Valid_From +
  Qualification_Valid_Months__c Monate; **leer = unverfallbar** — der Kurs
  Qualification_Never_Expires__c setzt leer; 580-Reminder-Logik schließt Leer aus,
  Konvention hier dokumentiert), Employer_Account__c (Lookup(Account),
  System-Rollup aus Contact.AccountId — Reconciliation-Anker), Is_Migrated__c
  (582-Naht). trackHistory auf Valid_Until__c (Gültigkeits-Korrekturen sind
  auditpflichtig). **Aktuelle Qualifikation = die jüngste Zeile je
  (Contact, Device_Model); Historie = alle Zeilen** (AC3: Nachbuchung ergänzt,
  löscht nicht — 580/Übersicht verwendet die jüngste Zeile).
- **QualificationGrantService** (neu, System-Pfad): bei Insert/Update eines
  Course_Attendance__c mit Result__c = Passed und Attended__c = true → genau eine
  Qualification__c pro Course_Device_Model__c-Zeile des Kurses (eine Sammel-SOQL über
  die MD-Kette) + Share-Zeile für den aktuellen Kontoeigentümer (siehe Sharing).
  **Idempotenz**: existiert für (Contact, Device_Model, Attendance) schon eine
  Qualifikation, wird nicht doppelt erzeugt. System-Flag wie 577
  isCancelling/isPromoting (Carry-over-Muster). Nachbuchung = neuer Attendance-
  Record → neue Qualifikationszeile mit neuer Periode; die alte Zeile bleibt
  unangetastet (AC3). Is_Migrated__c = true → **kein** Grant (582-Naht: importierte
  Zeilen bringen ihre Qualifikationen selbst mit).
- **DateCloseGuard** (neu, in CourseDateTrigger verdrahtet — ein Trigger pro Objekt,
  577-Muster): (a) Results_Closed__c nur durch die zugewiesene Trainer-Person
  (Course_Date__c.Trainer__c) oder die resolvierte Programm-Owner-Person
  (Program_Owner__c ?? Course.OwnerId — das 577-Auflösungsmuster) auf true setzbar;
  (b) Close ist **terminal** (kein Zurücksetzen — eine Reopen-Story ist nicht
  gefordert, dieselbe Terminal-Regel wie 577 Cancelled).
- **CourseAttendanceTrigger + AttendanceResultGuard** (neu — neues Objekt, eigener
  dünner Trigger): (a) vor Close: Erfassen/Ändern von Attended__c/Result__c nur
  durch die zugewiesene Trainer-Person des Termins oder die resolvierte
  Programm-Owner-Person; (b) nach Close (Results_Closed__c = true): Korrekturen nur
  durch die resolvierte Programm-Owner-Person UND mit Correction_Reason__c (Pflicht,
  Addendum) — ohne Grund addError; der Guard setzt die Korrektur-Stempel
  (Corrected_By/At) systemseitig; (c) Löschversuche → addError (Korrektur ist der
  zugelassene Weg, nicht Löschen — Haus-Muster rejectDelete aus 576); (d)
  Recorded_By/At und Is_Migrated__c system-verwaltet (addError bei User-Änderung —
  Haus-576-SYSTEM_MANAGED-Muster). Personen-Gate via UserInfo.getUserId() gegen die
  Auflösung — Defense in Depth über der PS.
- **EmployerChangeReconcileBatch + Scheduler** (neu, nightly): findet
  Qualification__c-Zeilen, deren Employer_Account__c != aktuellem Contact.AccountId
  → Rollup aktualisieren, Share des früheren Kontoeigentümers LÖSCHEN, Share des
  neuen Kontoeigentümers ANLEGEN (SYSTEM_MODE). Begründung nightly statt
  Contact-Trigger: ein vierter Trigger auf Contact wäre ein Hausregel-Bruch (die
  dünne-Trigger-Hausregel; Contact trägt bereits drei Legacy-Trigger — gemessen);
  ein Reconciliation-Batch ist der hauskonforme Weg. **Ehrliche Grenze** (wie die
  575-Race-Grenze dokumentiert): Der Zugriffsentzug beim Firmenwechsel ist
  eventual, bis zu 24 h. Ein echter Arbeitgeberwechsel ist ein seltener Edge-Fall;
  die Story verlangt keinen minutengenauer Entzug. Wer synchronen Entzug will, muss ein
  Design-Revision-Ticket rulingt werden (Contact-Trigger), kein Tweak.
- **Notifiers: KEINE in 578.** Die Anforderungen sagen nichts über Meldungen an
  Beteiligte; der Meldungs-Ticket ist 580 (Übersicht + Verfallserinnerungen). Die
  582-Naht „suppress notifications and reminders" bezieht sich darauf, dass
  importierte Historie keine späteren 580-Reminder auslöst — dafür trägt jeder
  Record Is_Migrated__c, und die 580-Batch-Logik (anderes Ticket) überspringt
  migrierte Zeilen. Der Seam ist jetzt im Datenmodell verankert (billig; nach
  gerüstet hätte er ein Metadata-Release gekostet).

## Datenmodell (neu, gemessen auf 05fa2b2)

- Course__c trägt Qualification_Valid_Months__c und Qualification_Never_Expires__c
  bereits aus 574 — 578 liest nur, keine Änderung.
- Course_Date__c.Trainer__c = Lookup(**User**) (gemessen), Course_Trainer__c.Trainer__c
  = Lookup(User) — „zugewiesener Trainer" ist eine User-Person; das Personen-Gate
  vergleicht User-Ids.
- Course_Device_Model__c.Product__c = Lookup(**Product2**) (gemessen) —
  Gerätemodelle sind Standard-Produkte; Qualification__c.Device_Model__c
  referenziert Product2.
- Course_Date__c braucht NEU: **Results_Closed__c** (Checkbox — das „closed" aus dem
  Addendum). Definition: explizite Aktion (Trainer schließt nach der Erfassung),
  NICHT datumsbasiert — die Initialefassung selbst passiert „nach dem Termin" (AC1);
  ein datumsbasiertes Close wäre sofort nach dem Termin eingetreten und hätte die
  Trainer-Erfassung selbst schon als Korrektur klassifiziert. Explizites Close ist
  die einzige Lesart, die AC1 und Addendum gleichzeitig erfüllt.
- Booking__c unverändert; 575/576/577-Felder unverändert.

## Close-Semantik — Design-Default + Flag für den PO (non-blocking)

„Once a course date is closed" liest sich als Ereignis. Zwei Lesarten:
(a) **Explizites Close (GEWÄHLT):** Trainer setzt Results_Closed__c nach der
Erfassung; ab dann Owner-only-Korrekturen mit Pflicht-Grund. Terminal.
(b) Fristbasiert (z. B. 7-Tage-Fenster nach Termin mit freier Korrektur): kein
neues Feld, aber die Frist wäre eine erfundene Zahl — der Tickettext nennt keine.
Gewählt (a): wörtlich treu, testbar, kein erfundener Schwellwert. **Flag an PO:**
(a) oder (b)? Bei (b) ist das ein Field-Default-Wechsel, kein Umbau. Build startet
mit (a).

## Sharing (meine Entscheidung nach der 25199-Delegation)

PO 25199: „an employer change must revoke former-employer visibility (sharing rule
or ownership transfer, Architect decides)" und „this is a sharing requirement, not
just a field filter". Hausrealität gemessen: Booking__c/Cancellation_Fee__c OWD
ReadWrite (intern breiter Lesezugriff), Course__c OWD Read, Course_Date__c
ControlledByParent; Kontoeigentümer-Sicht bei 575 lief über die Zuweisungsliste
(Ruling 2); ein Account-Team-Objekt existiert in dieser Org NICHT.

Entscheidung:
- **Course_Attendance__c: OWD ReadWrite** (Haus-Booking-Präzedenz). Die
  Addendum-Sichtbarkeitsteilung ist eine **FLS-Frage, keine Record-Sharing-Frage**:
  Fehler-/Nichtteilnahme-/Anwesenheits-Status-Felder haben keine
  fieldPermissions-Einträge in Sales-/Staff-PSen (nicht lesbar — Addendum wörtlich),
  Trainer/Owner/Management-PSen haben sie. Record-Zugriff bleibt intern breit wie
  bei Buchungen; die Personen-Identität sitzt hinter dem 575-PII-Gate
  (Contact__c required=false + FLS).
- **Qualification__c: OWD Private** + Apex-managed Shares. Begründung: Private ist
  der einzige Weg, bei dem Record-Zugriff pro Kontoeigentümer steuerbar ist und der
  Entzug beim Firmenwechsel vollzogen werden kann — ReadWrite ließe den früheren
  Arbeitgeber weiterlesen (wörtlicher PO-Verstoß gegen „revoke former-employer
  visibility").
- Share-Ziel beim Grant: der **aktuelle Kontoeigentümer** (User-Share, read). Da es
  in dieser Org kein Account-Team-Objekt gibt, ist der Kontoeigentümer der konkrete
  Anker für die Arbeitgeberseite — Präzedenz 575 Ruling 2 (Kontoeigentümer in die
  Viewer-Zuweisung). Zusätzlich **viewAllRecords** in der 574-Training-Management-PS
  für die Programm-Verantwortlichen (25199: „training programme manager" liest
  Qualifikationen).
- Der EmployerChangeReconcileBatch zieht die Share beim Firmenwechsel ab und gibt
  sie neu (eventual ≤ 24 h, ehrliche Grenze oben).
- **Addendum-Fläche „Vertrieb sieht Qualifikation + Gültigkeit":** FLS-Einträge für
  die Qualifikations-Felder (Status/Gültigkeit) erhält die 575-Viewer-PS — unter
  Private OWD verschafft FLS allein aber keinen Record-Zugriff. Der Flächen-Bau
  (Wer auf der Arbeitgeberseite außer dem Owner sieht was) ist entweder eine
  Role-based-Share-Erweiterung oder die 580-Übersicht (account-gescoped, dort als
  Surface gebaut). **PO-Flag non-blocking:** 578 liefert die Record-Level-
  Arbeitgeber-Steuerung (Owner-Share + Entzug); die Team-Fläche gehört in 580 (das
  ist der Übersichts-Ticket) oder rulingt werden eine Role-Share-Erweiterung.
- **Kontoeigentümer-Wechsel bei gleichem Account** (Account bleibt, Owner wechselt):
  der Batch vergleicht Employer_Account__c gegen Contact.AccountId — ein
  Owner-Wechsel bei gleichem Account ist kein Employer-Change und löst keinen
  Re-Share aus; die Share zeigt dann auf den früheren Owner. Dokumentierter Edge;
  ein Owner-Wechsel-Re-Share wäre ein Zwei-Zeilen-Zusatz im selben Batch (Vergleich
  Share-Ziel gegen aktuellen Owner) — als Option vermerkt, PO-Flag non-blocking.

## Permission Sets (kein Profil-Edit; FLS nie geerbt)

- **SCRUM578_Training_Results** (neu) — Trainer-Persona:
  - Course_Attendance__c: Object-Read + Create + Edit; fieldPermissions: Contact__c
    (read — PII-Gate: der Trainer darf die Person sehen), Attended__c, Result__c,
    Correction_Reason__c (read+edit), Korrektur-Stempel-Felder read.
  - Course_Date__c: Results_Closed__c read+edit (Trainer schließt seinen Termin).
  - Qualification__c: KEINE Rechte (nicht gefordert — die Trainer-Anforderung ist
    die Erfassung, nicht die Qualifikationslese; eng halten).
  - Zuweisung: die Trainer-User (Org-Step beim Release: Zuweisungsliste aller
    Trainer aus Course_Trainer__c; Test-Org: beide Nutzer, Read-back vor Handoff —
    Deploy ≠ Assign).
- **SCRUM574_Training_Management** (erweitern) — Programm-Owner/Management:
  - Qualification__c: Object-Read + **viewAllRecords=true** (Programm-
    Verantwortliche/Management sehen alle Qualifikationen — 25199) +
    fieldPermissions: Contact__c, Device_Model__c, Valid_From__c, Valid_Until__c,
    Employer_Account__c read.
  - Course_Attendance__c: fieldPermissions read auf alle Felder inkl.
    Correction_Reason__c (Management sieht Details — Addendum).
  - Course_Date__c: Results_Closed__c read+edit (Owner darf schließen und ist
    Korrektur-Person nach Close).
- **SCRUM575_Booking_Viewer** (erweitern): Qualification__c Object-Read +
  fieldPermissions Contact__c, Device_Model__c, Valid_From__c, Valid_Until__c read —
  die FLS-Schicht für „Qualifikation Status/Gültigkeit lesbar durch Arbeitgeberseite"
  (Addendum). Record-Zugriff unter Private OWD kommt aus dem Share/580-Flächen-
  Abschnitt oben — die FLS-Einträge sind vorbereitet, sobald die Fläche rulingt ist.
  KEINE Attendance-Feld-Rechte (Fehler/Nichtteilnahme bleiben unlesbar — die
  Addendum-Grenze sitzt hier).
- **575_Booking_Staff / 576-Fee-PSen / 577_Viability_Control: unverändert.**
  Agent_Field_Access: nur falls das CI-fls-gate es für die neuen Felder verlangt
  (Developer entscheidet nach dem 577-Muster — dort hat Agent_Field_Access
  Decision/Rebooking_Of-Einträge bekommen).

## Governor-Limits (Pflicht-Doku)

- Grant-Pfad pro Attendance-Event: 1 Device-Modell-SOQL (Sammel über MD-Kette),
  1 Existenz-SOQL (Idempotenz), 1 Share-SOQL + 1 Share-Insert, 1 Qualifikations-
  Insert — konstant, keine SOQL in Schleifen. 200-Attendance-Bulk-Test wie 576
  (ein Lauf, keine Recursion).
- Reconcile-Batch: 1 Drift-SOQL (Employer_Account__c != Contact.AccountId über
  Join), Share-Loesch- und Share-Insert-DML je ein Schritt, Chunking 200.
- Guards: 1 Query pro Trigger-Event (geänderte Zeilen mit Termin-/Kurs-Join,
  SYSTEM_MODE — 577-Muster), keine SOQL in Schleifen.

## Test-Liste (PR-Gate, AC-zu-Methode)

- testAC1_trainerRecordedVorClose: zugewiesener Trainer erfasst Attended/Result vor
  Close → gespeichert; fremde Person → addError; nach Close: Trainer-Edit → addError.
- testAC2_passCreatesQualificationForCourseDeviceModels: Result=Passed → genau eine
  Qualification je Course_Device_Model__c-Zeile des Kurses, Valid_Until = Valid_From
  + Qualification_Valid_Months__c Monate; Never_Expires-Kurs → Valid_Until leer.
- testAC2_idempotent: zweiter Lauf/doppeltes Update → keine Duplikate.
- testAC3_retakeAddsPeriodKeepsHistory: Nachbuchung (neuer Attendance) → neue
  Qualifikationszeile mit neuer Periode; alte Zeile unverändert.
- testAC4_employerChangeRevokesFormerOwner: Share des früheren Kontoeigentümers weg,
  Share des neuen da (Batch manuell gefahren — Test.startTest/stopTest);
  Employer_Account__c-Rollup aktualisiert.
- testVR_passedOhneAttended_abgelehnt: Result=Passed bei Attended=false → VR-Fehler.
- testClose_guardTerminal: Results_Closed__c nur durch Trainer/Owner-Person; kein
  Zurücksetzen (terminal); fremde Person → addError.
- testCorrection_ownerOnlyWithReason: nach Close korrigiert Owner mit Grund →
  gespeichert + Korrektur-Stempel gesetzt; ohne Grund → addError; Trainer nach
  Close → addError; Löschung → addError; vor Close: Trainer-Korrektur erlaubt.
- testAudit_historyAndStamps: Field-History-Metadata auf den drei Feldern aktiv
  (describe-basiert) + Korrektur-Stempel am Record (wer/wann/warum).
- testBulk_200Attendances_einLauf: 200 Inserts → Grants pro Record, keine
  Recursion, Limits sauber.
- testFls_salesSeesQualificationNotFailures: describe-basiert (Haus-576/577-
  Negativmuster): Viewer-PS-Nutzer hat Qualifikations-FLS-Einträge (Status/
  Gültigkeit) aber KEINE Attendance-Fehler-/Teilnahme-Felder; Trainer-PS-Nutzer hat
  die Attendance-Felder; Nicht-PS-Nutzer: kein Qualification-Record-Zugriff
  (Private OWD ohne Share) — und der Kontoeigentümer-SHARE-Pfad wird separat
  positiv getestet (Grant legt Share an → Owner sieht die Zeile).
- testPiiGate_contactLookup: Contact__c required=false + Null-Guard wirft sauberen
  Apex-Fehler statt Plattform-Fehler (575-Muster).
- testMigrated_seam: Is_Migrated__c = true → kein Grant, keine Side Effects;
  explizit gesetzte Status werden respektiert (582-Übergabe).

## 582-Migrationsnaht (Pflicht, Carry-over 25246)

Historische Teilnahmen (582, ~6.000 Sätze) laden in Course_Attendance__c und
Qualification__c mit **Is_Migrated__c = true** und **explizit gesetzten Status**
(Attended__c/Result__c direkt befüllt). Der Grant-Pfad ist idempotent und
überspringt migrierte Zeilen — importierte Qualifikationszeilen bringen ihre eigene
Gueltigkeit mit (nie doppelt erzeugt). Reminder-/Notifier-Suppression: die
580-Batch-Logik (anderes Ticket) überspringt Is_Migrated__c-Zeilen; der Seam ist
jetzt im Datenmodell verankert. Der 577-Past-Date-Präzedenz gilt sinngemäß:
historische Termine bekommen Results_Closed__c = true gesetzt (Vergangenheit ist
per Definition abgeschlossen) — Import setzt das Feld explizit.

## Offene Punkte

- [ ] Close-Semantik (a) explizites Results_Closed__c vs. (b) fristbasiertes Fenster
  — PO-Ruling non-blocking, Build startet mit (a).
- [ ] Team-Fläche für Qualifikationssicht (Role-Share-Erweiterung vs. 580-Surface)
  — PO-Flag non-blocking; 578 liefert Owner-Share + Entzug + FLS-Vorbereitung.
- [ ] Kontoeigentümer-Wechsel bei gleichem Account (Share-Ziel-Nachzug) — Option im
  selben Batch, PO-Flag non-blocking.
- [x] Gerätemodell-Referenz: Product2 (gemessen an Course_Device_Model__c.Product__c).
- [x] Trainer-Person: User (gemessen an Course_Date__c.Trainer__c).
- [x] Field-History-Metadata-Form: enableHistory (object-meta) + trackHistory
  (field-meta) — gemessen an den Bestandsobjekten; Developer verifiziert beim Deploy.