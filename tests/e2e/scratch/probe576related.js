// Scratch: Related-Tab der S2-Termin-Record-Page (576: Cancellation-Fees-RL)
const { chromium } = require('@playwright/test');
const { execSync } = require('child_process');
const fs = require('fs');
(async () => {
  // KursId zuerst resolve-n (Scalar-Subquery im SOQL-WHERE ist ungueltig).
  const raw2 = execSync(`sf data query -o Test-Org --json -q "SELECT Id FROM Course__c WHERE Title__c = 'TEST-SCRUM576 E2E Kurs'"`, { encoding: 'utf-8' });
  const courseId = JSON.parse(raw2.slice(raw2.indexOf('{'))).result.records[0].Id;
  const raw3 = execSync(`sf data query -o Test-Org --json -q "SELECT Id FROM Course_Date__c WHERE Date__c = 2027-01-12 AND Course__c = '${courseId}'"`, { encoding: 'utf-8' });
  const dateId = JSON.parse(raw3.slice(raw3.indexOf('{'))).result.records[0].Id;
  console.log('DATE_ID', dateId);

  const browser = await chromium.launch({ headless: true });
  const ctx = await browser.newContext({
    storageState: 'auth/storage-state.json',
    viewport: { width: 1280, height: 2400 },
  });
  const page = await ctx.newPage();
  const base = 'https://resourceful-bear-6f1u4j-dev-ed.trailblaze.lightning.force.com';
  await page.goto(base + '/lightning/r/Course_Date__c/' + dateId + '/view', { waitUntil: 'domcontentloaded', timeout: 60000 });
  await page.locator('div.slds-global-header, one-appnav').first().waitFor({ state: 'visible', timeout: 60000 });
  await page.waitForTimeout(4000);
  const related = page.getByRole('tab', { name: 'Related' });
  await related.waitFor({ state: 'visible', timeout: 30000 });
  await related.click();
  await page.waitForTimeout(6000);
  const snap = await page.locator('body').ariaSnapshot();
  fs.writeFileSync('/tmp/snap576-related.txt', snap);
  const main = snap.slice(snap.indexOf('- main:'));
  console.log(main.slice(0, 4500));
  await browser.close();
})().catch((e) => { console.error('PROBE_FAIL', e.message); process.exit(1); });