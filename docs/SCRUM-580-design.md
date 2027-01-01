# SCRUM-580 Design — Kunden-Qualifikationsübersicht und Verfallserinnerungen

Story: Als Kontoeigentümer sehe ich auf einen Blick, wie viele meiner Kundenleute pro
Gerätemodell, das sie bei uns haben, aktuell qualifiziert sind — und werde erinnert,
bevor eine Qualifikation abläuft, um rechtzeitig einen Refresher anzubieten.
Verbindliche Build-Spec. Quellen: Ticket-Beschreibung (Scope + 4 ACs), PO 25254 und
25261 (Ruling 25253(b): die Surface wird hier als account-gescapte Übersicht gebaut,
auf dem 578-Owner-Share-Fundament; Reminder-Regeln; 582-Naht; (c)-Mikro-Ticket bei
diesem Design-Start), User-Brief (once per person and course, not every day; suppressed
on existing refresher booking; no reminders for things long over; still-valid
qualifications show up correctly). Ist-Stand gemessen auf origin/master 7a2cfc5
(574+575+576+577+578 gemergt).

## Goal

Eine account-gescapte Übersicht (wer ist qualifiziert, bis wann — nebst Lücken-Flag)
auf dem 578-Fundament plus eine nächtliche Verfallserinnerung an den aktuellen
Kontoeigentümer: 3-Monats-Fenster, einmal pro Person und Kurs, gedämpft wenn schon
ein Refresher gebucht ist, migrierte Historie ausgenommen.

## ADR: LWC plus Apex-Controller über deklarativer Surface; Batch über Flow (Pflicht-Doku)

- Die 578-Qualifikationen liegen unter OWD **Private** plus Owner-Share. Reports,
  Related Lists und List Views respektieren Sharing — keine davon liefert die
  Addendum-Surface „Vertrieb sieht, wer qualifiziert ist und bis wann" für die
  Arbeitgeberseite. Die Fläche muss eine berechnete, account-gescapte Sicht sein.
- Haus-Präzedenz für LWC existiert (mehrere Bundle im Repo, gemessen:
  betreuungsuebergabe, commissionFinanceOverview, discountApprovalPanel u. a.).
  Controller = Apex (House-Default), Query im SYSTEM_MODE mit explizitem
  Zugriffs-Gate im User-Kontext (Describe-must-be-inside-user-context, Befund 2
  aus der 578-Test-Runde).
- Reminder = nightly Batch plus Scheduler (Haus-Form 553/577/578: Scheduler plus
  Batch, Notifier-Shape 1:1 ViabilityNotifier/RebookingNotifier: FeedItem plus
  Inline-Mail). Kein Flow — House-Regel, Flows haben hier wiederholt
  Deploy-/Schema-Probleme verursacht.

## Komponente 1 — Übersicht: LWC accountQualificationOverview plus QualificationOverviewController

- **LWC-Bundle** `accountQualificationOverview` auf der Account-Record-Seite
  (Lightning-Platzierung = Release-Org-Step, LRP nicht in Source Control — Haus-
  Muster aus 576/578).
- **QualificationOverviewController** (Apex, @AuraEnabled cacheable=true),
  Methode getOverview(accountId) liefert pro Gerätemodell: Anzahl aktuell
  qualifizierter Personen (Headcount), Status der Modelle mit Historie aber null
  Aktiven (Lücken-Flag), und die Personenzeile (Name, Modell, gültig von/bis oder
  „unbefristet", Aktiv/Abgelaufen).
- **Scoping ( AC1 plus AC4-Semantik):** Kontakte, deren **aktueller**
  Contact.AccountId gleich der angefragten Account-Id ist — die Source of Truth ist
  das Contact-Feld, nicht der Employer_Account__c-Rollup (der darf bis 24 h hinterher
  laufen, 578 ehrliche Grenze). Damit folgt die Übersicht automatisch dem
  Firmenwechsel: wer wegzog, fällt aus der alten Übersicht heraus, wer kam, kommt
  herein.
- **Aktuell-Definition:** je (Kontakt, Device_Model) die jüngste Zeile (max
  Valid_From; Gleichstand: letzte Id) — das ist die 578-Konvention „aktuelle
  Qualifikation = jüngste Zeile". Aktiv = Valid_Until__c leer (unbefristet) oder
  >= heute; sonst Abgelaufen. Nachbuchung: neue Zeile verdrängt die alte als
  aktuelle, beide bleiben in der Historie.
- **Lücken-Flag („models for which nobody at the customer is qualified any more"):**
  ein Modell wird geflaggt, wenn es für die Kontakte des Accounts eine
  Qualifikations-Historie gibt (mindestens eine Zeile, auch abgelaufen) und die
  aktive Zahl null ist. „Any more" setzt eine frühere Qualifikation voraus — das
  Modell ohne jede Historie wird nicht geflaggt (der Kunde „hat" es nach dieser
  Lesart nicht). **Interpretations-Flag für den PO (non-blocking):** falls
  „Gerätemodelle, die der Kunde bei uns hat" eine andere Quelle meinen sollte
  (z. B. künftige Asset-Nutzung — im Repo gemessen: Asset wird nirgends benutzt),
  ist das ein Scope-Zusatz, kein Tweak.
- **Zugriffs-Gate (drei Pfade, alle messbar):**
  (a) **Owner-Pfad:** anfragender User ist Account.OwnerId — er trägt die 578-
  Owner-Share auf den Qualifikationen seiner Leute, volle Anzeige.
  (b) **FLS-Pfad:** Qualification__c Objekt-FLS im User-Kontext lesbar
  (Schema.SObjectType...isAccessible() INNERHALB des User-Kontexts — Befund 2) —
  trägt die 575-Booking-Viewer-PS (Object-Read plus vier Feld-Einträge aus 578)
  und die 574-Management-PS.
  (c) Sonst: verweigert (leere Antwort plus Hinweistext — keine Datenpreisgabe).
  Feldspalten werden zusätzlich pro Feld per isAccessible gegated (ein Nutzer mit
  Teil-FLS sieht die Spalten, die er lesen darf). Die Query läuft im SYSTEM_MODE
  (umgeht Private OWD) — das Gate sitzt IM Controller, nicht in der Query.
- **582-Naht (Übersicht):** migrierte Zeilen (Is_Migrated__c = true) werden in der
  Übersicht GEZEIGT (wer noch gültig ist, soll korrekt auftauchen — User-Brief);
  die Naht trifft nur die Reminder-Logik (Komponente 2).

## Komponente 2 — Verfallserinnerung: QualificationExpirationBatch plus Scheduler

- **Neues Feld:** Qualification__c.**Expiration_Reminded__c** (Checkbox,
  System-verwaltet — Guard: User-Änderung addError, Haus-SYSTEM_MANAGED-Muster
  aus 576/578; der Batch ist der einzige Schreiber). FLS-Read-Eintrag in der
  574-Management-PS (Transparenz plus CI-fls-gate: ein neues Feld braucht einen
  PS-Eintrag — Haus-Regel).
- **Auswahl (eine Dynamic-SOQL, Haus-577-Form: Daten im Apex rechnen und binden,
  Bare-Date-Literale via String.valueOf, Arithmetic auf TODAY refusiert):**
  Valid_Until__c nicht leer AND Valid_Until__c >= TODAY AND Valid_Until__c <=
  TODAY.plusMonths(3) AND Is_Migrated__c = false AND Expiration_Reminded__c =
  false. damit: „long over" (vergangenes Valid_Until) feuert nie (User-Brief),
  Unbefristete (leer) feuern nie, migrierte Historie (582-Naht) feuert nie.
- **Gruppierung (AC2: „at most once per person and course"):** Auswahl nach
  (Contact__c, Course__c) gruppieren — EINE Meldung pro Person und Kurs, auch wenn
  das Kurs-Ergebnis mehrere Gerätemodell-Zeilen ergibt (ein Kurs deckt mehrere
  Modelle ab, gemessen an Course_Device_Model__c). Alle Zeilen der Gruppe werden
  nach Versand markiert; ein zweiter Lauf durch dieselbe Zeile ist still.
- **Refresher-Dämpfung (AC3):** eine Gruppe wird ÜBERSPRUNGEN, wenn für den
  Kontakt eine Buchung existiert: Booking__c mit Contact__c = Kontakt,
  Course_Date__r.Course__c = Kurs der Gruppe, Status__c = 'Booked' (GVS
  SCRUM575_Booking_Status — Werte gemessen: Booked/Waiting/Cancelled) und
  Course_Date__r.Date__c >= TODAY (Zukünftiger Termin = Refresher läuft).
  **Übersprungene Gruppen werden NICHT markiert** — die Dämpfung ist nächtlich
  re-evaluiert: Wird die Buchung vor dem Verfall wieder storniert, feuert die
  Erinnerung später korrekt. Eine Booking-SOQL für alle Gruppen des Laufs
  (Contact IN), Gruppierung in Apex — keine SOQL in Schleifen.
  **PO-Flag (non-blocking):** striktes Brief-Wortlaut „already booked" unterdrückt
  nur Status Booked; Waiting bleibt bewusst NICHT gedämpft (wer wartet, hat noch
  keinen Platz — die Erinnerung soll ihn zum Buchen motivieren). Falls der PO
  Waiting auch dämpfen will: Zwei-Zeilen-Änderung im Status-Filter.
- **Empfänger (AC4: „The reminder goes to the account owner"):** der aktuelle
  Kontoeigentümer = Account( Contact.AccountId ).OwnerId (Source of Truth wie oben,
  eine Account-SOQL für alle Empfänger). Kein Account am Kontakt → Log-only
  (577-Empfänger-Ketten-Muster).
- **Notifier-Shape (Haus 1:1 ViabilityNotifier/RebookingNotifier, gemessen):**
  FeedItem-Bundle (Database.insert, allOrNone=false, SYSTEM_MODE) plus
  Messaging.SingleEmailMessage-Liste, ein Versand am Ende. Inhalt pro Gruppe:
  Personenname, Kurstitel, Gerätemodell(e), Verfallsdatum, Refresher-Hinweis.
- **Versand-Cap (Default 50 Gruppen pro Lauf, anpassbar):** die Marker werden nur
  für tatsächlich versendete Gruppen gesetzt; Überlauf rutscht in den nächsten
  Lauf (Fenster ist 3 Monate breit — Volumen ist klein). Das fängt die
  Messaging-Governor-Risiken ab (578-Notifier-Bundle-Cap-Lektion) und hält „not
  every day" plus Nachtragsfähigkeit gleichzeitig.
- **CRON:** Vorschlag '0 15 5 * * ?' (Haus-Slots gemessen: 03:00/04:00/04:30/06:00
  reserviert, 05:00 = 577 Viability, 05:30 = 578 Reconcile — 05:15 frei).
  System.schedule ist Release-Org-Step (Haus 550/553/577/578-Präzedenz): ohne ihn
  läuft nichts; Test-Org nach Absprache Developer, Prod DevOps.

## Datenmodell (neu/erweitert, gemessen auf 7a2cfc5)

- Qualification__c Felder auf master (gemessen): Attendance__c, Contact__c,
  Course__c, Device_Model__c, Employer_Account__c (Lookup Account), Is_Migrated__c,
  Valid_From__c, Valid_Until__c (Date) — NEU nur Expiration_Reminded__c (Checkbox).
- Course_Date__c.Date__c = Date (gemessen) — Refresher-Zukunftscheck.
- Booking__c.Status__c = restricted Picklist, GVS SCRUM575_Booking_Status:
  Booked/Waiting/Cancelled (gemessen).
- LWC-Bundle neu; Account-Record-Seite bekommt das Bundle (Lightning-Org-Step).

## Permission Sets (kein Profil-Edit; FLS nie geerbt)

- **SCRUM574_Training_Management** (erweitern): Expiration_Reminded__c read
  (Transparenz plus fls-gate). Übersicht-Sicht für Management läuft über die
  vorhandenen Qualifications-FLS-Einträge plus viewAllRecords (578).
- **SCRUM575_Booking_Viewer:** unverändert — die 578-Fundament-Einträge
  (Object-Read plus Contact/Device_Model/Valid_From/Valid_Until read) sind genau
  die Spalten der Übersicht (gemessen).
- **KEINE neue PS.** Der Owner-Pfad der Übersicht braucht keine PS (Owner-Share
  aus 578 plus Owner-Check im Controller). Prod-Zuweisungsliste (Release-Org-Step):
  574-Mgmt und 575-Viewer an die bestehenden Inhaber; Kontoeigentümer laufen über
  den Owner-Pfad ohne PS-Zuweisung.

## Governor-Limits (Pflicht-Doku)

- Controller pro Aufruf: Account-SOQL (Owner-Check) plus eine
  Qualification-plus-Kontakt-Join-SOQL (SYSTEM_MODE) — konstant, Aggregation in
  Apex-Maps, keine SOQL in Schleifen; cacheable=true.
- Batch pro Lauf: eine Auswahl-Drift-SOQL, eine Booking-SOQL (Contact IN), eine
  Account-SOQL (Empfänger) — konstant; FeedItem- und Mail-Bundles je ein DML-
  Schritt; Chunking 200 Zeilen; Cap 50 Gruppen (Versand-Backpressure).
- Marker-DML: ein Update-Schritt für alle versendeten Zeilen (SYSTEM_MODE).

## Test-Liste (PR-Gate, AC-zu-Methode)

- testAC1_headcountPerDeviceModel: zwei aktive Personen auf Modell X → Headcount
  2; Gruppierung pro Modell; Modell Y mit einer Aktiven → 1.
- testAC1_gapFlag: Modell mit Historie aber 0 Aktiven → geflaggt; Modell mit
  Aktiven → nicht; Modell ohne Historie → nicht („any more"-Semantik).
- testAC1_employerChangeScoping: Kontakt wechselt Account A→B — Übersicht A ohne
  ihn, Übersicht B mit ihm (Contact.AccountId-Scoping, ohne Reconcile-Batch).
- testAC1_retakeLatestRow: alte abgelaufene plus neue aktive Zeile → aktiv
  (jüngste Zeile zählt), beide in der Historie.
- testAC2_window: Valid_Until heute plus 89 Tage → Erinnerung; plus 91 → keine;
  gestern → keine („long over"); leer → keine (unbefristet).
- testAC2_oncePerPersonCourse: zwei Modell-Zeilen gleicher (Person, Kurs) → EINE
  Meldung, beide Zeilen markiert; zweiter Lauf → still.
- testAC3_refresherSuppressed: Booked-Buchung auf Zukunfts-Termin desselben
  Kurses → keine Meldung, KEIN Marker; Buchung storniert → Meldung im Folgelauf;
  Waiting-Buchung → Meldung feuert (dokumentierter Default, PO-Flag offen).
- testAC4_recipientAccountOwner: FeedItem plus Mail gehen an den aktuellen
  Kontoeigentümer; Kontakt ohne Account → Log-only.
- testSeam_migrated: Is_Migrated__c = true → nie erinnert (auch nicht im Fenster).
- testFls_overviewAccess: Viewer-PS-Nutzer sieht Spalten (describe-basiert,
  Haus-576/578-Negativmuster, Describe inside user context); Nutzer ohne PS und
  ohne Owner-Pfad → verweigert; Owner ohne PS → volle Anzeige über Owner-Pfad.
- testBulk_200Quals_einLauf: Chunking, Cap-Verschiebung (-marker nur für
  gesendete), Limits sauber, ein Lauf.

## 582-Migrationsnaht (Pflicht, Carry-over 25261)

Reminder-Logik schließt Is_Migrated__c = true aus (Auswahl-Filter). Die Übersicht
zeigt migrierte gültige Qualifikationen korrekt („still valid show up correctly",
User-Brief) — die Naht ist bewusst nur auf die Erinnerung gelegt. Abgelaufene
migrierte Zeilen tauchen in der Übersicht als „Abgelaufen" auf (ehrlich) und feuern
nie eine Erinnerung.

## Release-Org-Steps (Pflicht-Doku)

- System.schedule '0 15 5 * * ?' für QualificationExpirationScheduler (Vorschlag;
  Haus-Slot frei — gemessen: 05:00/05:30 belegt, 03:00/04:00/04:30/06:00
  reserviert). Test-Org nach Absprache Developer, Prod DevOps.
- Lightning-Platzierung des LWC-Bundles auf der Account-Record-Seite (LRP, nicht
  in Source Control — Haus-Muster).
- Prod-PS-Zuweisungsliste: 574_Training_Management plus 575_Booking_Viewer an die
  bestehenden Inhaber (Fundament); Owner-Pfad ohne PS-Zuweisung.
- Der (c)-Follow-up aus Ruling 25253 ist ein EIGENES Mikro-Ticket (bei diesem
  Design-Start angelegt, siehe Jira) — nicht Teil dieses Deltas.

## Offene Punkte

- [ ] PO-Flag (non-blocking): Waiting-Buchung als Refresher-Dämpfung — Default
  NEIN (strikt „booked"); Zwei-Zeilen-Änderung wenn der PO anders will.
- [ ] PO-Flag (non-blocking): Lücken-Flag-Denominator — Design-Lesart „Modelle mit
  Historie bei den Kontakten des Accounts" („any more"); andere Quelle (z. B.
  Asset) wäre ein Scope-Zusatz.
- [x] Empfänger der Erinnerung: Account-Owner (AC4 wörtlich — keine Frage offen).
- [x] Fenster: 3 Monate (Brief plus AC2 wörtlich).
- [x] Granularität: einmal pro Person und Kurs (AC2 wörtlich; Gruppierung
  über Modell-Zeilen hinweg).
- [x] Surface-Ruling: 25253(b) plus 25254 — account-gescapte Übersicht hier, auf
  dem 578-Owner-Share-Fundament.