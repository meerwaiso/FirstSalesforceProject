import { test } from '@playwright/test';
import { resolveOrg } from './org';
import { execSync } from 'child_process';
// SCRUM-502 probe c: the object home's edit surface — every control that could
// change a Website value, and what the record page lists as probable duplicates
// BEFORE and AFTER the values are edited. Read-only, nothing is written here.
function sfQuery(sql: string): any[] {
  const raw = execSync(`sf data query --target-org Test-Org -q "${sql}" --json`,
    { encoding: 'utf-8', stdio: ['pipe', 'pipe', 'pipe'] });
  return JSON.parse(raw.replace(/\x1b\[[0-9;]*[a-zA-Z]/g, '')).result.records;
}
test('probe502c', async ({ page }) => {
  const origin = resolveOrg().lightningUrl;
  const rec = sfQuery("SELECT Id FROM Account WHERE Name='United Oil & Gas, Singapore'")[0];
  const id = String(rec.Id);
  for (const suffix of ['/view', '/edit']) {
    await page.goto(origin + '/lightning/r/Account/' + id + suffix, { waitUntil: 'domcontentloaded', timeout: 90000 });
    try { await page.waitForSelector('.slds-global-header', { state: 'visible', timeout: 40000 }); } catch {}
    await page.waitForTimeout(9000);
    console.log('### ' + suffix + ' -> ' + page.url() + ' title=' + await page.title());
    const flat0 = await page.evaluate(() => document.body.innerText);
    const flat = flat0.replace(/\s+/g, ' ');
    console.log('  probable_duplicate_words=' +
      ((flat.match(/probable duplicate/gi) || []).length) + ' business_names=' +
      ['United Oil & Gas Corp.', 'United Oil & Gas, UK', 'United Oil & Gas, Singapore']
        .map((n) => n + '=' + (flat.includes(n) ? 'yes' : 'NO')).join(' '));
    for (const b of await page.locator('button').evaluateAll((es) => es.map((e) => (e.getAttribute('aria-label') || e.textContent || '').trim()))) {
      if (/edit|website|change|save|cancel|action/i.test(b)) console.log('  button ' + b);
    }
    for (const t of await page.getByRole('textbox').evaluateAll((es) => es.map((e) => (e.getAttribute('aria-label') || e.getAttribute('name') || e.getAttribute('placeholder') || '').trim()))) {
      if (/website|name|city|street|phone/i.test(t)) console.log('  textbox ' + t);
    }
  }
})
