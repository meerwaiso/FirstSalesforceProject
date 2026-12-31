import { test, expect } from '@playwright/test';
import { execSync } from 'child_process';
import { requireData } from './preflight';
import { openRecordDetails, expectFieldVisible } from './record-page';

/**
 * [SCRUM-577] Tester-E2E: Layout-Rendition auf den Record-Seiten — der
 * einzige Punkt, den der Architect org-seitig nicht selbst verifizieren
 * konnte (dokumentiertes Retrieve-Hang-Risiko, Pruefframe 25242).
 *
 * Delta aus dem Review-Fix df2c284: Course Date Layout + Decision__c (Edit)
 * + Viability_Notified__c (Readonly); Course Layout + Program_Owner__c (Edit);
 * Booking Layout + Rebooking_Of__c (Readonly). Labels (gemessen an den
 * Feld-XMLs): 'Decision', 'Viability Notified', 'Program Owner',
 * 'Rebooking Of'.
 *
 * Die Kaskaden-Logik selbst ist live verifiziert (scr577-e2e-*.apex +
 * Org-Readback: 5x Cancelled+Company, 5x Fee 0 EUR, Rebook C2x2/C3x3 mit
 * Links) — diese Spec prueft nur die Sichtbarkeit der neuen Felder.
 */

function sfQuery(soql: string): any[] {
  const raw = execSync(`sf data query --query ${JSON.stringify(soql)} --json`, {
    encoding: 'utf-8',
    stdio: ['pipe', 'pipe', 'pipe'],
  });
  const data = JSON.parse(raw.replace(/\x1b\[[0-9;]*[a-zA-Z]/g, ''));
  return data?.result?.records ?? [];
}

const KURS_TITLE = 'TEST-SCRUM577 Rebook Kurs';
const C2_DATE = '2027-01-25';

let kursId: string;
let c2Id: string;
let rebookBookingId: string;

test.describe('SCRUM-577 Layout-Rendition (Tester-E2E)', () => {
  test.beforeAll(() => {
    const kurs = sfQuery(`SELECT Id, Title__c FROM Course__c`);
    const k = kurs.find((r: any) => r.Title__c === KURS_TITLE);
    if (!k) throw new Error(`Kurs-Fixture '${KURS_TITLE}' fehlt — Seed ausfuehren.`);
    kursId = k.Id;
    const dates = sfQuery(`SELECT Id FROM Course_Date__c WHERE Course__c = '${kursId}' AND Date__c = ${C2_DATE}`);
    if (!dates.length) throw new Error(`C2-Termin ${C2_DATE} fehlt — Seed/Kaskade ausfuehren.`);
    c2Id = dates[0].Id;
    requireData([
      { ac: 'Layout', what: 'C1 gecancelt (Kaskade gelaufen)', soql: `SELECT Id FROM Course_Date__c WHERE Course__c = '${kursId}' AND Date__c = 2027-01-20 AND Decision__c = 'Cancelled'` },
      { ac: 'Layout', what: 'Rebook-Buchung auf C2 mit Link', soql: `SELECT Id FROM Booking__c WHERE Course_Date__c = '${c2Id}' AND Rebooking_Of__c != null AND Status__c = 'Booked'` },
    ]);
    const reb = sfQuery(`SELECT Id FROM Booking__c WHERE Course_Date__c = '${c2Id}' AND Contact__r.LastName = 'Scr577C1A'`);
    if (!reb.length) throw new Error('Rebook-Buchung Scr577C1A auf C2 fehlt.');
    rebookBookingId = reb[0].Id;
  });

  test.use({ viewport: { width: 1280, height: 2400 } }); // Skill 546

  test('[Layout] Course-Date-Seite zeigt Decision + Viability Notified', async ({ page }) => {
    test.setTimeout(180000);
    // expectFieldVisible (Haus-Helper) statt Snapshot-Scan: auto-wartet 15 s
    // (Felder malen ~6 s nach dem Header — gemessen an der Booking-Seite,
    // 21:16-Lauf) und schlaegt mit Retrieve-Hinweis fehl, wenn das Layout
    // das Feld wirklich nicht hat. openRecordDetails ist ein No-op, wenn
    // Details schon offen ist (Booking/Course-Date oeffnen auf Details).
    await openRecordDetails(page, `/lightning/r/Course_Date__c/${c2Id}/view`);
    await expectFieldVisible(page, 'Decision');
    await expectFieldVisible(page, 'Viability Notified');
  });

  test('[Layout] Course-Seite zeigt Program Owner', async ({ page }) => {
    test.setTimeout(180000);
    await openRecordDetails(page, `/lightning/r/Course__c/${kursId}/view`);
    await expectFieldVisible(page, 'Program Owner');
  });

  test('[Layout] Booking-Seite zeigt Rebooking Of', async ({ page }) => {
    test.setTimeout(180000);
    await openRecordDetails(page, `/lightning/r/Booking__c/${rebookBookingId}/view`);
    // Probe 21:18 bestaetigt: listitem 'Rebooking Of' + Link auf die alte
    // Buchung (BKG-0018) rendert auf der Details-Seite.
    await expectFieldVisible(page, 'Rebooking Of');
  });
});