// Scratch: Booking-Record-Page Struktur (577: Rebooking Of Feld)
const { chromium } = require('@playwright/test');
const { execSync } = require('child_process');
const fs = require('fs');
(async () => {
  const q = (soql) => {
    const raw = execSync(`sf data query -o Test-Org --json -q ${JSON.stringify(soql)}`, { encoding: 'utf-8' });
    return JSON.parse(raw.slice(raw.indexOf('{'))).result.records;
  };
  const kursB = q("SELECT Id FROM Course__c WHERE Title__c = 'TEST-SCRUM577 Rebook Kurs'")[0].Id;
  const dates = q(`SELECT Id, Date__c FROM Course_Date__c WHERE Course__c = '${kursB}'`);
  const c2 = dates.find(d => d.Date__c === '2027-01-25').Id;
  const reb = q(`SELECT Id FROM Booking__c WHERE Course_Date__c = '${c2}' AND Contact__r.LastName = 'Scr577C1A'`);
  const bookingId = reb[0].Id;
  console.log('BOOKING_ID', bookingId);

  const browser = await chromium.launch({ headless: true });
  const ctx = await browser.newContext({ storageState: 'auth/storage-state.json', viewport: { width: 1280, height: 2400 } });
  const page = await ctx.newPage();
  const base = 'https://resourceful-bear-6f1u4j-dev-ed.trailblaze.lightning.force.com';
  await page.goto(base + '/lightning/r/Booking__c/' + bookingId + '/view', { waitUntil: 'domcontentloaded', timeout: 60000 });
  await page.locator('div.slds-global-header, one-appnav').first().waitFor({ state: 'visible', timeout: 60000 });
  await page.waitForTimeout(5000);
  const snap = await page.locator('body').ariaSnapshot();
  fs.writeFileSync('/tmp/snap577-booking.txt', snap);
  // Tablist? Heading? Erste 3000 Zeichen des main-Bereichs:
  const i = snap.indexOf('- main:');
  console.log(snap.slice(i, i + 3000));
  await browser.close();
})().catch((e) => { console.error('PROBE_FAIL', e.message); process.exit(1); });