import { execSync } from 'child_process';
import { test } from '@playwright/test';
import { openRecordDetails } from './record-page';

const ORG = 'Test-Org';
function soql(query: string): any {
  const out = execSync(
    `sf data query --query "${query.replace(/"/g, '\\"')}" --target-org ${ORG} --json 2>/dev/null || true`,
    { env: { ...process.env, FORCE_COLOR: '0' }, encoding: 'utf-8' },
  );
  return JSON.parse(out.slice(out.indexOf('{'))).result;
}
function contactId(lastName: string): string {
  const recs = soql(`SELECT Id FROM Contact WHERE LastName='${lastName}'`).records;
  if (recs.length !== 1) throw new Error(`fixture ${lastName} not found`);
  return recs[0].Id;
}

for (const name of ['AAA-SCRUM-542-ONE', 'AAA-SCRUM-542-RESETCALL', 'AAA-SCRUM-542-RESETMAIL']) {
  test(`probe542-${name.slice(-8)}`, async ({ page }) => {
    test.setTimeout(240000);
    const id = contactId(name);
    await openRecordDetails(page, `/lightning/r/Contact/${id}/view`);
    await page.waitForTimeout(2500);
    const snap = await page.ariaSnapshot();
    const lines = snap
      .split('\n')
      .filter((l) => /Verpasste Anrufe in Folge|Letzter verpasster Anrufversuch|Anderen Kanal versuchen/.test(l));
    console.log(`PROBE542-${name}\n` + lines.slice(0, 12).join('\n'));
  });
}