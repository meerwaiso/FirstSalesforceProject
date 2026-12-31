# SCRUM-574 Notizen (tester-agent)

## Org-Stand (gemessen 31.12.2026 via sf, Test-Org)
- 4 Objekte vorhanden: Course__c, Course_Date__c, Course_Trainer__c, Course_Device_Model__c (EntityDefinition)
- Trigger deployed: CourseDateTrigger, CourseTrainerTrigger, CourseDeviceModelTrigger (ApexTrigger, Tooling)
- PS-Assigned: SCRUM574_Training_Management + SCRUM574_Training_Viewer an JEDE BOTH users:
  005WU000017tEKLYA2 (devops-agent), 005WU000017tBhRYAU (Meerwais Osmani) — PermissionSetAssignment
- Course-Objekte: 0 Records (Sauber). Absence__c: 2 Records (Meerwais 31.10.-20.11.2026, Automated Process 02.-12.11.2026) — beide Fenster VERGANGEN, kein Konflikt mit Fixture-Datum today+30.
- TabDefinition LIKE '%Course%' = LEER -> Tabs NICHT in Org; Lightning-Platzierung bleibt offener DevOps-Schritt.
  Records nur ueber Direkt-URL /lightning/r/<Object>/<Id>/view erreichbar.
- Product2-Kandidaten: 01tWU00000UYKPeYAP 'Wheeled Assembly System', 01tWU00000UYKPdYAP 'Robotic Arm Assembly System'
- CLI-User = devops-agent (System Administrator), hat beide PS -> Seed-Laeufe laufen als dieser User.

## Prüffrahmen (Architect, Jira 25204)
- AC1/AC2 UI-Nachweis in beiden UIs (Classic Layout aus Quelle; Lightning-Platzierung = Org-Schritt DevOps)
- AC3/AC4 Guard-Negative inkl. unbefristeter Abwesenheit + intra-Bulk-Doppelbelegung
- AC5 Vergangenheits-Sperre (Aenderung vor Termin frei, danach gesperrt)
- Negativaccess gegen Nutzer ohne PS (runAs)
- 200-Datensatz-Bulk-Nachweis

## Developer-Testklasse SCRUM574_CourseCatalogueTest (479 Zeilen, 12 Tests)
Methoden: setup, grantPs, testPositive_volleAnlage_geht, testG1_ohneFreigabe_blockt,
testG2_abwesenheit_blockt, testG2_unbefristet_blockt, testG3_doppelbelegung_amSelbenTag_blockt,
testG3_intraBulk_doppeltePairung_blockt, testBulk_200Termine_einTriggerlauf_dreiQueries,
testG4_vergangenerTermin_gesperrt, testValidityRule_xor, testCapacityUndMinRule,
testJunctions_doppeltePaare_blockiert, testFls_ohnePs_feldInvisibleUndEditVerweigert.
- FLS-Test (Zeile 441-479) gelesen: echt (runAs ohne PS -> isAccessible false + Update wirft DmlException; Precondition OWD-Read-Assert vorhanden).
- LUECKE fuer eigene Tester-Klasse: Viewer-PS-Verhalten NICHT abgedeckt (Reader darf lesen, Edit verweigert, Absence__c fuer Viewer unsichtbar).

## Befunde 31.12. (Tester-Lauf)
- **AC1 = GRUEN (Org-UI):** Details-Tab oeffnet bei diesen Objekten von SELBST
  (anders als Contact — tab "Details" [selected] gemessen). Feldzeilen:
  "Price 500,00 €", "Qualification validity (months) 12", "Qualification never
  expires", "Course title". Related-Tab: 3 Related Lists mit Daten —
  "Course dates (1)" (Zeile 30.01.2027/Our premises/devops-agent/10),
  "Course trainers (1)" (devops-agent), "Course device models (1)"
  (Wheeled Assembly System). Org-Course-Layout == Branch-Layout (retrieve-Diff
  nur Zeilenend-Unterschied).
- **AC2 = ROT (Defekt, Org-LAYOUT-DRIFT):** Org-Layout "Course Date Layout"
  enthaelt Trainer__c UND Min_Participants__c NICHT (retrieve+diff gemessen:
  Org hat 1 Spalte Course/Capacity/Date/Location/Name, `<layoutColumns/>` leer,
  miniLayout ohne beide Felder). Branch-Layout hat beide (seit dem einzigen
  Commit 124afe0). Record-Page rendert exakt die Org-Feldmenge -> Trainer +
  Mindestteilnehmer fuer den Nutzer unsichtbar. FLS AUSGESCHLOSSEN: SOQL als
  CLI-User liefert Trainer__c=005WU000017tEKLYA2, Min_Participants__c=3;
  Management-PS hat fieldPermissions fuer beide (Repo-Datei gelesen).
  Zusaetzlich: Tabs (Course__c, Course_Date__c) in Quelle, aber NICHT in Org
  (TabDefinition LIKE '%Course%' = leer) -> Phase-3-Deploy (Layouts+Tabs)
  unvollständig. Fix = Developer deployt Branch-Layouts+Tabs in Test-Org.
- **Apex (eigene Runs):** Developer-Suite 12/12 Pass (Run 707WU00001dzjv2,
  Tests Ran 13 = 12 Methoden + Setup-Zeile; deklariert 12 @isTest-Methoden +
  1 Klassen-Annotation = 13 Treffer im grep — counts stimmen).
  SCRUM574_TesterAccessTest 2/2 Pass (Deploy RunSpecifiedTests, 5.8s):
  Viewer liest optional Felder / Edit+Create verweigert; Viewer Absence
  unsichtbar + Kontrollgruppe Management sichtbar.
- **Deploy-Pitfall:** Single-File-Deploy braucht die .cls-meta.xml explizit
  (ConversionError "File not found" ohne sie) — beide Quelle-Pfade angeben.
- **E2E-Spec:** tests/e2e/SCRUM-574-course-catalogue.spec.ts — AC1-Test gruen
  erwartet, AC2-Test rot bis Layout-Redeploy (Assert bleibt am AC orientiert).

## Re-Test 31.12. 13:30 (nach Layout-Redeploy des Developers)
- Org-Read-back (selbst gemessen): TabDefinition = 2 Zeilen (Course__c 'Courses',
  Course_Date__c 'Course Dates'; vorher 0). Layout-Retrieve-Diff gegen Branch:
  1 Zeile (Zeilenende), KEINE Feldanderungen — Trainer__c/Min_Participants__c
  nicht mehr im Diff => Org-Feldsatz == Branch.
- E2E Run 13:30 (Worktree wt-SCRUM-574-r2, Head a356d09): **2/2 PASS** —
  AC1 (Preis/Gueltigkeit/Device-Models/Trainer) und AC2 (Ortstyp/Trainer/
  Kapazitaet/Mindestteilnehmer) gruen. Defekt SCRUM-579 verifiziert behoben.
- Apex unveraendert gueltig (kein Code-Change seit Run 707WU00001dzjv2:
  12/12 + TesterAccessTest 2/2).
- Urteil: GRUEN -> SCRUM-574 an DevOps (Deployment), SCRUM-579 verifiziert.

## Fixture-Plan (E2E)
- Seed: tests/e2e/scr574-e2e-seed.apex (idempotent, Title__c-Filter in Memory — Textfelder oft nicht SOQL-filterbar)
- Course 'TEST-SCRUM574 Robotik Basics', Price 500, Validity 12 Monate (XOR-VR erfuellt)
- Trainer = devops-agent User; Junctions: Course_Trainer + Course_Device_Model (Wheeled Assembly System)
- Course_Date: today+30, Own_Premises, Capacity 10, Min 3 — Guard-Konflikte vermieden (s.o.)
- Sweep/Cleanup: Title-Match in Memory, Children vor Parents loeschen (Haus-Teardown-Regel)