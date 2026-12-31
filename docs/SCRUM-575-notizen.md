# SCRUM-575 Notizen (architect-agent)

- Base: origin/master @ 1139437 — SCRUM-574 ist gemergt (PR #317, squash 1139437, gemergt von DevOps nach Testurteil GRÜN 25208 + PO-Release 25211). Merge-Head 289f1f8 (test-only Delta: TesterAccessTest, E2E-Spec, Seed, Notizen).
- Worktree: /home/fino/Desktop/SoftwareProjects/Salesforce/wt-575, Branch feature/SCRUM-575-booking-waitlist. Shared checkout liegt auf feature/SCRUM-424 mit fremden Modifikationen — nicht dort arbeiten.
- House-Patterns für 575 (verifiziert auf origin/master):
  - Concurrency: LagerBestandService.cls (SCRUM-566) — SELECT ... FOR UPDATE, Lock-Reihenfolge sortiert nach Id, static-Flag für System-Pfade gegen Guard.
  - Notification: DemoReservationNotifier.cls (SCRUM-553) — FeedItem + inline Messaging.SingleEmailMessage, E-Mail-Limit-Check, Bulk-Sammeln + Dedup pro User, SYSTEM_MODE, @TestVisible sentInTest-Seam. Kein EmailTemplate-Verzeichnis im Repo.
  - Demo_Reservation__c OWD = ReadWrite (internal-only Präzedenz).
- 574-Fakten aus dem mergeden Stand: Course_Date__c hat Capacity__c, Date__c, Trainer__c; CourseDateTrigger = before insert/update (575 fügt after update für Kapazitätserhöhung hinzu — ein Trigger pro Objekt).
- PO-Kommentar 25196 (575): Booking verknüpft Person (Contact) + Termin; Status booked/waiting + Request-Timestamp; CRUD: anlegen/stornieren = sales/service; lesen = zugewiesener Trainer + booking staff + account team; Wartelisten-Reihenfolge system-managed; FLS: Teilnehmername/-mail = PII, nur booking staff/trainer/account team; Sharing: Kontoeigentümer muss sehen (Architect entscheidet); keine kundenorientierte Sharing.
- 574→575-Notiz-Entscheidung: Booking prüft Trainer-Verfügbarkeit NICHT nach (Trainer ist beim Termin fix, 574-Guards decken ab) → booking staff brauchen KEINE Absence__c-FLS.
- Required-Felderweisung: Contact__c muss required=false sein, damit fieldPermissions-Entry (PII-Gate) überhaupt deploybar ist (SCRUM-505-Messung); Null-Wert per Apex-Guard.
- Offene Punkte für PO (non-blocking): Kapazitäts-Unterschreitung unter Booked-Anzahl (kein Demoten in 575), Account-Owner außerhalb der PS-Gruppen, Interpretation des Notification-Empfängers (CreatedById).
- Design-Doc: docs/SCRUM-575-design.md (dieser Branch).
## Befunde 31.12.2026 (Test-Iteration, Runs 707WU00001e0XJf..707WU00001e0fs3)

- Org-Code war veraltet: BookingHandler ohne localUsed/SYSTEM_MODE -> alle
  Inserte wurden 'Booked'. Fix: alle 4 Klassen + 2 Trigger neu deployed.
  MERKE: 'Deploy Succeeded' heisst nicht, dass die aktuelle Fassung in der
  Org liegt - nach jedem Patch neu deployen und gegen die Org-Diff pruefen.
- Test-Kontext enforcet Object-Permissions NICHT fuer SOQL/DML in runAs()
  (gemessen: Diag 707WU00001e0frg - Negativ-User ohne PS, isAccessible()=false,
  sah trotzdem rows=1 und insertete erfolgreich). FLS-Negativtests muessen
  describe-basiert sein (isAccessible/isCreateable/isUpdateable).
- MIXED_DML im Test: Account-Insert NACH User-Update wirft
  MIXED_DML_OPERATION (Run 707WU00001e0jTp). Haus-536-Muster (Zeile 225):
  User-Deaktivierung (Setup) nach Non-Setup-DML ist OK; umgekehrt nicht.
  Fallback-Test nutzt deshalb das @testSetup-Fixtur-Konto statt eigenem
  Account-Insert.
- Layout 'Booking__c-Course Booking Layout': <layoutColumns/> drittes leeres
  Element + style TwoColumnsTopToBottom -> 'Too many columns for section
  style'. Two-Column-Layouts haben genau 2 layoutColumns.
- Coverage nach 12 Methoden (Run 707WU00001e0fs3, 100%):
  BookingCapacityGuard 97.5, BookingHandler 91.5, Notifier 93.3,
  Service 94.5, BookingTrigger 100, CourseDateTrigger 100.
- SCRUM575_DiagSharingTest (Wegwerf-Diag) aus dem Tree geloescht; Org-Kopie
  neutralisiert (leere Klasse) - Org-Loeschung fuer Mensch/DevOps vorgemerkt
  (sf org delete ist per Deny-Rule gesperrt).
- ASCII-only in Apex-Quellen: em/en-Dashes in Kommentaren ersetzen
  (4x war das schon passediert - House-Scan vor jedem Commit).
