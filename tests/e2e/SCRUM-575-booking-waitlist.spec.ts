import { test, expect } from '@playwright/test';
import { execSync } from 'child_process';
import { requireData } from './preflight';
import { openRecordPage } from './record-page';

/**
 * [SCRUM-575] Tester-E2E: AC5 als UI-Nachweis (Architect-Prueffrahmen 25219:
 * "AC5 als UI-Nachweis per E2E — Lightning-Platzierung des Buchungsobjekts ist
 * ein Org-Schritt von DevOps, Classic-Fallback rendert bis dahin").
 *   AC5  Booked- und Waiting-Personen sind pro Termin sichtbar.
 * AC1-AC4 + Rulings + Guards + Bulk + FLS-Negativ liegen in der Apex-Suite
 * (SCRUM575_BookingWaitlistTest, 11 Methoden) + Tester-Ergänzung
 * (SCRUM575_TesterAccessTest). Diese Spec prüft nur die Sichtbarkeit im UI.
 *
 * Fixture: eigener Kurs 'TEST-SCRUM575 E2E Kurs', Termin Kapazitaet 2,
 * Buchungen A/B (Booked) + C (Waiting) — Seed: tests/e2e/scr575-e2e-seed.apex.
 * DOM-Muster nach SCRUM-574 (gemessen 31.12.): Record-Pages custom Objekte
 * oeffnen auf Details; Related Lists liegen auf dem Tab "Related", Headings
 * tragen den Count (Prefix-Regex), Zeilen als gridcell/rowheader; Viewport
 * 1280x2400 (Skill 546), sonst rendern die Zeilen nicht.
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

const COURSE_TITLE = 'TEST-SCRUM575 E2E Kurs';

let dateId: string;
let bookedNames: string[] = [];
let waitingNames: string[] = [];

test.describe('SCRUM-575 Booking waitlist (Tester-E2E)', () => {
  test.beforeAll(() => {
    // Seed laeuft separat: sf apex run --file tests/e2e/scr575-e2e-seed.apex -o Test-Org
    const courses = sfQuery('SELECT Id, Title__c FROM Course__c');
    const c = courses.find((r: any) => r.Title__c === COURSE_TITLE);
    if (!c) throw new Error(`Course-Fixture '${COURSE_TITLE}' fehlt — Seed ausfuehren.`);

    const dates = sfQuery(`SELECT Id, Date__c FROM Course_Date__c WHERE Course__c = '${c.Id}'`);
    if (!dates.length) throw new Error('Termin-Fixture fehlt — Seed ausfuehren.');
    dateId = dates[0].Id;

    requireData([
      { ac: 'AC5', what: 'Termin-Fixture (Kapazitaet 2)', soql: `SELECT Id FROM Course_Date__c WHERE Id = '${dateId}' AND Capacity__c = 2` },
      { ac: 'AC5', what: '2 Booked-Buchungen', soql: `SELECT Id FROM Booking__c WHERE Course_Date__c = '${dateId}' AND Status__c = 'Booked'`, min: 2 },
      { ac: 'AC5', what: '1 Waiting-Buchung', soql: `SELECT Id FROM Booking__c WHERE Course_Date__c = '${dateId}' AND Status__c = 'Waiting'`, min: 1 },
    ]);

    // Namen ueber Relationship (sf --json: nested — Haus-Befund 574-Spec).
    const bookings = sfQuery(`SELECT Contact__r.FirstName, Contact__r.LastName, Status__c FROM Booking__c WHERE Course_Date__c = '${dateId}'`);
    for (const b of bookings) {
      const cr = b.Contact__r ?? b['Contact__r'];
      const name = `${cr?.FirstName ?? ''} ${cr?.LastName ?? ''}`.trim();
      if (b.Status__c === 'Booked') bookedNames.push(name);
      if (b.Status__c === 'Waiting') waitingNames.push(name);
    }
    if (!bookedNames.length || !waitingNames.length) {
      throw new Error(`Fixture-Buchungen unvollstaendig: booked=${JSON.stringify(bookedNames)} waiting=${JSON.stringify(waitingNames)}`);
    }
  });

  test.use({ viewport: { width: 1280, height: 2400 } }); // Skill 546

  test('[AC5] Termin zeigt gebuchte und wartende Personen', async ({ page }) => {
    test.setTimeout(180000);
    await openRecordPage(page, `/lightning/r/Course_Date__c/${dateId}/view`);

    const related = page.getByRole('tab', { name: 'Related' });
    await related.click();
    await page.waitForTimeout(4000); // Controls malen nach dem Tab-Wechsel (gemessen)
    const snap = await page.locator('body').ariaSnapshot();

    // Related-List-Heading mit Count (Skill 4b2: Prefix-Regex, Label = Plural).
    // LOCATOR PENDING PROBE: exaktes Label ('Bookings (3)' vs 'Course bookings (3)')
    expect(snap, 'Bookings-Related-List fehlt auf dem Termin').toMatch(/heading "[^"]*[Bb]ookings? \(\d+\)"/);
    // Alle Fixture-Personen sichtbar, mit ihrem Status:
    for (const n of bookedNames) expect(snap, `Booked-Person '${n}' fehlt`).toContain(n);
    for (const n of waitingNames) expect(snap, `Waiting-Person '${n}' fehlt`).toContain(n);
    expect(snap, 'Status Booked nicht sichtbar').toContain('Booked');
    expect(snap, 'Status Waiting nicht sichtbar').toContain('Waiting');
  });
});