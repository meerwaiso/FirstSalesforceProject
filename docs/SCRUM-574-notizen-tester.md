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

## Fixture-Plan (E2E)
- Seed: tests/e2e/scr574-e2e-seed.apex (idempotent, Title__c-Filter in Memory — Textfelder oft nicht SOQL-filterbar)
- Course 'TEST-SCRUM574 Robotik Basics', Price 500, Validity 12 Monate (XOR-VR erfuellt)
- Trainer = devops-agent User; Junctions: Course_Trainer + Course_Device_Model (Wheeled Assembly System)
- Course_Date: today+30, Own_Premises, Capacity 10, Min 3 — Guard-Konflikte vermieden (s.o.)
- Sweep/Cleanup: Title-Match in Memory, Children vor Parents loeschen (Haus-Teardown-Regel)