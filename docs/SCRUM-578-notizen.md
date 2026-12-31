# SCRUM-578 Notizen — gemessene Fakten (Architekt-Design-Runde, 31.12.2026)

- master 05fa2b2 = 574+575+576+577 gemergt (1139437, d72aae8, d05b625, 05fa2b2).
- Course_Date__c.Trainer__c = Lookup(**User**); Course_Trainer__c.Trainer__c = Lookup(User) — Trainer sind User-Personen.
- Course_Device_Model__c.Product__c = Lookup(**Product2**) — Geraetemodelle sind Standard-Produkte.
- Course_Date__c.Course__c = MasterDetail → Course__c; Course_Date__c OWD = ControlledByParent.
- OWD gemessen: Course__c Read, Booking__c ReadWrite, Cancellation_Fee__c ReadWrite; enableHistory=false in allen gelesenen object-meta (578-Audit: enableHistory + trackHistory noetig).
- Course__c Felder: Price__c, Program_Owner__c (577), Qualification_Never_Expires__c, Qualification_Valid_Months__c, Title__c — Gueltigkeits-Felder liegen schon auf dem Kurs (574).
- Training-PS-Serie auf master: 574_Training_Management, 574_Training_Viewer, 575_Booking_Staff, 575_Booking_Viewer, 576_Fee_Management, 576_Fee_Viewer, 577_Viability_Control.
- 575-PII-Gate-Muster (Design-Zeile 26): Contact__c Lookup required=false + Apex-Null-Guard — required-Felder verweigern fieldPermissions (SCRUM-505 Messung); Identität hinter Contact-FLS; OWD ReadWrite.
- Contact traegt DREI Legacy-Trigger (ContactDataQuality, ContactLeftGuard, ContactLoeschanfrage) → ein vierter waer Hausregel-Bruch → Employer-Change per nightly Reconcile-Batch (eventual ≤ 24 h, dokumentierte ehrliche Grenze).
- Techniker_Qualifikation__c existiert (Einsatz-Domaene: Gueltig_Bis__c, Qualifikation__c, Techniker__c) — andere Domain, nur Form-Hinweis.
- PO 25199: Erfassung = nur zugewiesener Trainer; Qualifikation lesen = Kontoteam des AKTUELLEN Arbeitgebers + Programm-Manager; Employer-Change muss frueheren Arbeitgeber-Zugriff entziehen — „sharing requirement, not just a field filter", Mechanik = Architect-Entscheidung; PII-Klassifizierung.
- PO 25246 Carry-over: 575-PII-Gate, 577-System-Flag/Guard-Muster (Decision-Feld-Lebenszyklus = Haus-Beispiel), 582-Naht (Import respektiert explizite Status, unterdrueckt Notifications/Reminder; 577-Past-Date-Naht = Praezedenz).
- Addendum (25212/Beschreibung): attended/not attended + passed/failed; Vertrieb sieht Qualifikation+Gueltigkeit, NIE Fehler/Nichtteilnahme; geschlossene Termine nur Owner-Korrektur mit Pflicht-Grund; Audit (field history or equivalent).
- Design-Entscheidungen 578: explizites Close (Results_Closed__c, terminal) als Default + PO-Flag (b) fristbasiert; Qualification__c OWD Private + Share auf aktuellen Kontoeigentümer + viewAllRecords in 574-Management-PS; Attendance OWD ReadWrite + FLS-Gate auf Fehler-/Teilnahmefeldern; KEINE Notifier in 578 (580 ist der Meldungs-Ticket); Is_Migrated__c auf beiden Objekten (582-Seam); VR SCRUM578_Result_Rule (Passed erfordert Attended); rejectDelete auf Attendance; Team-Flaeche fuer Qualifikationssicht = PO-Flag (Role-Share vs 580-Surface).
- Worktree: /home/fino/Desktop/SoftwareProjects/Salesforce/wt-578, Branch feature/SCRUM-578-attendance-qualification von origin/master 05fa2b2.
## Developer-Notizen (Build-Runde, 31.12.2026)

- **Shape-Oracle-Befund (gemessen, Dry-Run 0AfWU00000eO4Ej0AK):** "Cannot set
  sharingModel to ReadWrite on a CustomObject with a MasterDetail relationship
  field" - MD auf Course_Date__c UND OWD ReadWrite (beide Design-Wuensche) sind
 plattformausschliessend. Course__c OWD Read + ControlledByParent-Erbe haette auch
  unter MD jeden Nicht-Owner-Trainer vom Erfassen ausgeschlossen (AC1 taub).
Resolution: Lookup + required=true + deleteConstraint=Restrict = 575-Haus-ADR
  wortwuertlich (Booking__c.Course_Date__c-Doku zitiert 578-Teilnahme selbst:
  "Kaskadenloesung wuerde Historie zerstoeren"). Design-Abweichung im Feld-
  description + Jira-Handoff dokumentiert; Architect bitte im Review gegenlesen.
- enableHistory=true auf beiden neuen Objekten: Form noch unbestaetigt (kein
  Bestandsobjekt mit enableHistory=true) - Dry-Run ist das Shape-Oracle.

## Build-Runde Phase 3 (31.12.2026)

- enableHistory=true auf beiden neuen Objekten: vom Shape-Oracle bestaetigt
  (Dry-Run 0AfWU00000eO4Hx0AK Succeeded).
- PS-Erweiterungen gegen das Design: 574-Mgmt bekommt EDIT auf dem
  Korrektur-Pfad (Attended/Result/Correction_Reason + alle Stempel-Felder)
  + Course_Attendance__c object edit - Design sagte "read on all fields",
  aber der Owner-Korrektur-AC ohne Edit-FLS unausfuehrbar (Guard stampft
  Corrected_By/At im USER-Kontext, Haus-576-Muster: Stempelfelder editierbar
  in der Personen-PS). Trainer-PS (neu, SCRUM578_Training_Results):
  Recorded/Corrected-Stempel editierbar aus demselben Grund.
- 575-Viewer: Qualification-Object-Read + 4 Feld-Eintraege (Design).
- Layouts + Tabs nach dem 577-Praezedenz-Befund (alle user-facing Felder
  auf Layouts): 2 neue Object-Layouts, Results_Closed__c auf dem Course
  Date Layout, 2 Tabs.
- Test-Fixturen: Course_Trainer__c-Junction VOR Trainer__c-Setzung noetig
  (574-G1 "trainer not approved", gemessen an CourseDateHandler:124).
- testFls: ALLE mkUser calls vor jeglicher Nicht-Setup-DML (MIXED_DML-
  Reihenregel); ein startTest-Paar pro Methode (FinalException-Falle).
- testAC4: Contact OwnerId=formerOwner + Update in runAs(formerOwner) -
  Sharing-sicher unter jedem Contact-OWD-Modell.
- testMigrated: beide Zeilen Is_Migrated=true (erste Fassung lies eine
  nicht-migrierte Zeile -> Grant -> 0-Assert haete rot werden).
