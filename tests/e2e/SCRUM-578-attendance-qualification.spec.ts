import { test, expect } from '@playwright/test';
import { execSync } from 'child_process';
import { requireData } from './preflight';
import { openRecordDetails, expectFieldVisible } from './record-page';

/**
 * [SCRUM-578] Tester-E2E: Layout-Rendition (Pruefframe 25249:
 * 'Results_Closed__c auf dem Termin-Record, zwei neue Objekt-Tabs').
 * Die Tabs sind org-seitig per TabDefinition-Query belegt (2 Zeilen,
 * 574-Praezedenz: Metadata-Evidenz statt UI-Nav-Snapshot). Diese Spec
 * prueft das Feld auf der Record-Seite. Label gemessen an der Feld-XML:
 * 'Results closed'.
 */

function sfQuery(soql: string): any[] {
  const raw = execSync(`sf data query --query ${JSON.stringify(soql)} --json`, {
    encoding: 'utf-8',
    stdio: ['pipe', 'pipe', 'pipe'],
  });
  const data = JSON.parse(raw.replace(/\x1b\[[0-9;]*[a-zA-Z]/g, ''));
  return data?.result?.records ?? [];
}

const KURS_TITLE = 'TEST-SCRUM578 E1 Kurs';

let kursId: string;
let terminId: string;

test.describe('SCRUM-578 Layout-Rendition (Tester-E2E)', () => {
  test.beforeAll(() => {
    const kurs = sfQuery(`SELECT Id, Title__c FROM Course__c`);
    const k = kurs.find((r: any) => r.Title__c === KURS_TITLE);
    if (!k) throw new Error(`Kurs-Fixture '${KURS_TITLE}' fehlt — Seed ausfuehren.`);
    kursId = k.Id;
    const termine = sfQuery(
      `SELECT Id, Results_Closed__c FROM Course_Date__c WHERE Course__c = '${kursId}' AND Results_Closed__c = true`
    );
    if (!termine.length)
      throw new Error('Kein geschlossener Termin fuer die E1-Kurs-Fixture — Seed/AC1 ausfuehren.');
    terminId = termine[0].Id;
    requireData([
      { ac: 'Layout', what: 'Geschlossener Termin hat Attendance-Zeilen', soql: `SELECT Id FROM Course_Attendance__c WHERE Course_Date__c = '${terminId}'` },
    ]);
  });

  test.use({ viewport: { width: 1280, height: 2400 } }); // Skill 546

  test('[Layout] Termin-Record zeigt Results closed', async ({ page }) => {
    test.setTimeout(180000);
    // expectFieldVisible (Haus-Helper): Auto-Wait 15 s (Felder malen ~6 s
    // nach Header — 577-Befund), harte Asserts sonst.
    await openRecordDetails(page, `/lightning/r/Course_Date__c/${terminId}/view`);
    await expectFieldVisible(page, 'Results closed');
  });
});