# SCRUM-565 Test-Notizen (Tester) — Arbeitsdatei, wird mit committet

Ticket: Testen / tester-agent. Branch feature/SCRUM-565-einsatzplanung (Head a2f3ff1, Code 18f6210).

## AC-Liste (PO Kommentar 25093, 16 Kriterien)
1. Qualifikations-Hartsperre am Einsatztag (Planung UND Vorschlag, nicht nur Warnung)
2. 30-Tage-Warnung bei ablaufender Qualifikation + betroffene Einsätze
3. Vorschlag nur: gueltige Qualifikation, keine Abwesenheit, freie Zeit (8h)
4. Ranking: kennt Kunde zuerst, dann freie Zeit
5. Keine Ueberlappung; >=1h Fahrt zwischen verschiedenen Orten
6. Ausserhalb Oeffnungszeiten: Warnung, Speichern nur mit Pflicht-Grund
7. Ausfall -> Replan-Liste (SLA-Termin auf, Gleichstand Dringlich vor Normal)
8. Historie je Aenderung (wer/wann/warum); Absage Pflicht-Grund; Fall bleibt offen
9. Techniker sieht eigene Einsätze heute+7 Tage mit Kunde/Adresse/Ansprechpartner/Geraeten/Problem
10. Nach Einsatz: Ankunft/Abgang/Taetigkeit/Geloest; ungelöst -> Folge-Einsatz referenziert ersten
11. Abgeschlossen unveränderbar; Korrektur separater Eintrag
12. Fall mit offenem Einsatz nicht schließbar
13. Vor Ort gelöst + kein offener Einsatz -> Fallbesitzer-Info, System schließt nicht
14. Im Fall: nächster Einsatz mit Datum + Techniker sichtbar
15. SLA 2/5 Arbeitstage; 1 AT vor Ende Erinnerung (einmalig); danach Eskalation Serviceleitung (einmalig)
16. Monatsübersicht: Anzahl, Erstlösungsquote, Fehleinsätze+Gründe, Auslastung, SLA

CRUD/FLS (25094): Disposition alle/ändern; Techniker nur eigene + Abschluss-Felder, interne Notizen
nur Techniker/Disposition/Serviceleitung; Service alle sehen + Anfrage anlegen, kein Zuweisen/Verschieben;
Vertrieb eigene Kunden, OHNE Interne_Notiz__c/Taetigkeit__c; Serviceleitung wie Disposition + Bericht.

## Org-Fakten (gemessen)
- 3 Delivered_Device__c-Datensätze in Test-Org -> Fixtures nötig.
- 6 PS: SCRUM565_Einsatz_{Disposition,Service,Serviceleitung,System,Techniker,Vertrieb}; zugewiesen an
  devops-agent + Meerwais Osmani (12 PSA-Zeilen, Read-back Architect).
- Scheduler-Job 08eWU00000y9xTCYAY WAITING.
- Phase 4 deployt (Reports/LWC/FlexiPages, 8 Komponenten).
- OWD Private (Org-Step), Owner=Techniker sonst Creator.

## Dev-Tests (30 MethodEN, 32 Runs): Klassennamen
SCRUM565PlanungGateTest (GateA-F, RollenGuard), SCRUM565VorschlagTest (Aura-Entry, Technikersicht,
pruefeZugriff, Ranking, Filter, Replan, Sharing), SCRUM565CaseGuardTest (FallSperre, FollowUp, Rollup,
FallInfo, DeleteGuard, SLA-Batch, Scheduler).

## Tester-Plan
- E2E: tests/e2e/SCRUM-565-einsatzplanung.spec.ts (Record Page mit Record-ID, Vorschlag-Komponente,
  Meine Einsaetze, Report Monatsübersicht) — Locators per Probe, NICHT raten.
- Apex: eigene Negativ-Klasse SCRUM565TesterAccessTest (runAs): Vertrieb ohne Notiz-FLS,
  Techniker auf fremdem Einsatz, Service ohne Zuweisungsrecht.
- Bestehende 3 Klassen per RunSpecifiedTests erneut fahren (unabhängige Bestätigung).

## Befunde
(sofort hier eintragen)
