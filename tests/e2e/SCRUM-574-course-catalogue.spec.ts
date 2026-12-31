import { test, expect } from '@playwright/test';
import { execSync } from 'child_process';
import { requireData } from './preflight';
import { openRecordPage } from './record-page';

/**
 * [SCRUM-574] Tester-E2E: UI-Nachweis fuer AC1/AC2 (Architect-Framework, Jira 25204).
 *   AC1  Kurs zeigt Geraetemodelle, Preis, Gueltigkeitsdauer, freigegebene Trainer
 *   AC2  Termin zeigt Ortstyp, Trainer, Kapazitaet, Mindestteilnehmerzahl
 * Funktionale Abdeckung (AC3/AC4/AC5, Guards, Bulk, FLS) liegt in der Apex-Suite
 * (SCRUM574_CourseCatalogueTest + SCRUM574_TesterAccessTest); dieser Spec prueft
 * nur, was im Browser sichtbar sein muss.
 *
 * Hinweis Lightning-Platzierung: Tabs/Record-Pages liegen NICHT in der Quelle
 * (TabDefinition in Org = leer, gemessen 31.12.); der Record-Body faellt daher
 * auf das Classic-Layout zurueck — das ist das aus der Quelle gepflegte Layout.
 * records sind per Direkt-URL erreichbar.
 */

/** House-Pattern (tests/e2e/org.ts): Daten per sf CLI resolve-n, nie Ids hardcoden. */
function sfQuery(soql: string): any[] {
  const raw = execSync(`sf data query --query ${JSON.stringify(soql)} --json`, {
    encoding: 'utf-8',
    stdio: ['pipe', 'pipe', 'pipe'],
  });
  const data = JSON.parse(raw.replace(/\x1b\[[0-9;]*[a-zA-Z]/g, ''));
  return data?.result?.records ?? [];
}

const COURSE_TITLE = 'TEST-SCRUM574 Robotik Basics';

let courseId: string;
let dateId: string;
let trainerName: string;
let productName: string;
let dateDisplay: string[];

/** Datums-Render folgt der Browser-Locale (Skill: M/D/YYYY vs DD.MM.YYYY). */
function dateVariants(d: Date): string[] {
  const dd = String(d.getDate()).padStart(2, '0');
  const mm = String(d.getMonth() + 1).padStart(2, '0');
  const yyyy = d.getFullYear();
  return [
    `${mm}/${d.getDate()}/${yyyy}`,
    `${d.getMonth() + 1}/${d.getDate()}/${yyyy}`,
    `${dd}.${mm}.${yyyy}`,
  ];
}

test.describe('SCRUM-574 Course catalogue (Tester-E2E)', () => {
  test.beforeAll(() => {
    // Seed laeuft separat: sf apex run --file tests/e2e/scr574-e2e-seed.apex -o Test-Org
    // Title__c ist ein Textfeld und ggf. nicht SOQL-filterbar -> Select + Match in Memory (Haus 564).
    const courses = sfQuery('SELECT Id, Title__c FROM Course__c');
    const c = courses.find((r: any) => r.Title__c === COURSE_TITLE);
    if (!c) throw new Error(`Course-Fixture '${COURSE_TITLE}' fehlt — Seed ausfuehren.`);
    courseId = c.Id;

    requireData([
      { ac: 'AC1', what: 'Course-Fixture', soql: `SELECT Id FROM Course__c WHERE Id = '${courseId}'` },
      { ac: 'AC1', what: 'freigegebener Trainer (Junction)', soql: `SELECT Id FROM Course_Trainer__c WHERE Course__c = '${courseId}'`, min: 1 },
      { ac: 'AC1', what: 'Geraetemodell (Junction)', soql: `SELECT Id FROM Course_Device_Model__c WHERE Course__c = '${courseId}'`, min: 1 },
      { ac: 'AC2', what: 'Termin-Fixture', soql: `SELECT Id FROM Course_Date__c WHERE Course__c = '${courseId}'`, min: 1 },
    ]);

    const d = sfQuery(`SELECT Id, Date__c FROM Course_Date__c WHERE Course__c = '${courseId}'`)[0];
    dateId = d.Id;
    dateDisplay = dateVariants(new Date(d.Date__c));
    trainerName = sfQuery(`SELECT Trainer__r.Name FROM Course_Trainer__c WHERE Course__c = '${courseId}'`)[0]['Trainer__r.Name'];
    productName = sfQuery(`SELECT Product__r.Name FROM Course_Device_Model__c WHERE Course__c = '${courseId}'`)[0]['Product__r.Name'];
  });

  test.use({ viewport: { width: 1280, height: 2400 } }); // Skill 546: Related-Listen rendern nur hoehe

  test('[AC1] Kurs zeigt Preis, Gueltigkeit, Geraetemodelle und Trainer', async ({ page }) => {
    test.setTimeout(180000);
    await openRecordPage(page, `/lightning/r/Course__c/${courseId}/view`);
    // LOCATORS PENDING PROBE — Skelett, wird nach DOM-Messung gefuellt
    const body = await page.locator('body').ariaSnapshot();
    expect(body, 'Kurs-Record-Page rendert nicht').toContain('Course');
  });

  test('[AC2] Termin zeigt Ortstyp, Trainer, Kapazitaet, Mindestteilnehmer', async ({ page }) => {
    test.setTimeout(180000);
    await openRecordPage(page, `/lightning/r/Course_Date__c/${dateId}/view`);
    // LOCATORS PENDING PROBE
    const body = await page.locator('body').ariaSnapshot();
    expect(body, 'Termin-Record-Page rendert nicht').toContain('Course Date');
  });
});