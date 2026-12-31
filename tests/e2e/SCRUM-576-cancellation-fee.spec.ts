import { test, expect } from '@playwright/test';
import { execSync } from 'child_process';
import { requireData } from './preflight';
import { openRecordPage } from './record-page';

/**
 * [SCRUM-576] Tester-E2E: UI-Nachweis fuer die Gebuehren-Sicht auf dem Termin
 * (Pruefframe Architect 25231: "Betraege laut Ruling 25224 fuer Viewer
 * sichtbar"). CLI-User traegt SCRUM576_Fee_Viewer -> Betraege muessen in der
 * Related List "Cancellation Fees" auf dem Course_Date-Record rendern.
 *
 * Die Live-Fee-Logik (Stufen, Snapshot, Waiver, Company/Substitution) ist per
 * Apex-Seed/Cancel-Skript + Org-Readback verifiziert (scr576-e2e-*.apex,
 * 7/7 Szenarien OK) — diese Spec prueft nur die UI-Sichtbarkeit.
 *
 * Fixture: S2-Termin 2027-01-12 (N=7, Customer, half 200 EUR bei Price 400,
 * nicht waived). DOM-Muster nach SCRUM-574/575: Related-Lists auf dem Tab
 * "Related", Headings mit Count, Viewport 1280x2400 (Skill 546).
 */

function sfQuery(soql: string): any[] {
  const raw = execSync(`sf data query --query ${JSON.stringify(soql)} --json`, {
    encoding: 'utf-8',
    stdio: ['pipe', 'pipe', 'pipe'],
  });
  const data = JSON.parse(raw.replace(/\x1b\[[0-9;]*[a-zA-Z]/g, ''));
  return data?.result?.records ?? [];
}

const COURSE_TITLE = 'TEST-SCRUM576 E2E Kurs';
const S2_DATE = '2027-01-12';

let dateId: string;

test.describe('SCRUM-576 Cancellation fee UI (Tester-E2E)', () => {
  test.beforeAll(() => {
    const courses = sfQuery('SELECT Id, Title__c FROM Course__c');
    const c = courses.find((r: any) => r.Title__c === COURSE_TITLE);
    if (!c) throw new Error(`Course-Fixture '${COURSE_TITLE}' fehlt — Seed ausfuehren.`);
    const dates = sfQuery(`SELECT Id FROM Course_Date__c WHERE Course__c = '${c.Id}' AND Date__c = ${S2_DATE}`);
    if (!dates.length) throw new Error(`S2-Termin ${S2_DATE} fehlt — Seed ausfuehren.`);
    dateId = dates[0].Id;
    requireData([
      { ac: 'UI-Fee', what: 'Fee auf S2-Termin (half 200 EUR)', soql: `SELECT Id FROM Cancellation_Fee__c WHERE Course_Date__c = '${dateId}' AND Fee_Amount__c = 200 AND Cancellation_Reason__c = 'Customer' AND Waived__c = false` },
    ]);
  });

  test.use({ viewport: { width: 1280, height: 2400 } }); // Skill 546

  test('[UI] Termin zeigt Gebuehr mit Betrag fuer Viewer-Gruppe', async ({ page }) => {
    test.setTimeout(180000);
    await openRecordPage(page, `/lightning/r/Course_Date__c/${dateId}/view`);
    const related = page.getByRole('tab', { name: 'Related' });
    await related.click();
    await page.waitForTimeout(4000);
    const snap = await page.locator('body').ariaSnapshot();
    // LOCATOR PENDING PROBE: exaktes Heading-Label ('Cancellation Fees (1)'?)
    expect(snap, 'Cancellation-Fees-Related-List fehlt auf dem Termin').toMatch(/heading "[^"]*[Cc]ancellation [Ff]ees? \(\d+\)"/);
    expect(snap, 'Gebuehrenbetrag 200,00 EUR nicht sichtbar (Ruling 25224)').toContain('200,00 €');
    expect(snap, 'Stornogrund Customer nicht sichtbar').toContain('Customer');
  });
});