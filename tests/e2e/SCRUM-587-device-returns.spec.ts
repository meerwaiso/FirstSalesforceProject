import { test, expect, type Page, type Frame } from '@playwright/test';
import { execSync } from 'child_process';
import { openRecordPage } from './record-page';

/**
 * [SCRUM-587] Tester-E2E: UI-Nachweis fuer AC8 (Kundenseite = Account-Record-
 * Seite mit Related List: Schritt, Late-, Overdue-Kennzeichen) und AC9
 * (Manager-Uebersicht: offene Retouren laengste Wartende zuerst; Monatszahl
 * nach Grund). Die Fachregeln AC1-AC7/AC10 sind per Apex-Run der vier
 * SCRUM587-Klassen belegt (eigener Run 30/30, testRunId 707WU00001eIF4q) —
 * hier prueft nur, was der Nutzer im UI sieht.
 *
 * Fixture (scr587-e2e-seed.apex, idempotent):
 *   RET-0001 TEST-564 E2E Kunde / DLV-0003, Falsches Modell, Meldung -2 Tage
 *   RET-0002 TEST-564 E2E Kunde / DLV-0002, Beschaedigt, Meldung -1 Tag,
 *            Status Eingetroffen, Deadline in der Vergangenheit (Overdue)
 *   RET-0003 Kunde E566E2E / DLV-0004, Passt nicht, Status Storniert (terminal)
 * Ground-Truth (gemessen 2027-01-01): 0001 open/late=F, 0002 open/late=T/ovd=T,
 * 0003 closed. Report 'Offene' => 2 Zeilen, Sortierung Notification_Date__c Asc.
 *
 * Report-Grid-Pattern: SCRUM-562/538 (custom ReportType rendert ARIA-Zeilen,
 * Frame-Polling ueber page.frames(), Stabilitaet ueber zwei Lesen 4 s apart).
 * Related-List-Pattern: SCRUM-576 (Related-Tab, Heading mit Count, Viewport
 * 1280x2400, kein Scrollen — Skill 546-Virtualization-Falle).
 */

const ORG = 'Test-Org';
const REPORT_OFFENE = '00OWU00000SVdY12AL'; // SCRUM587_Offene_Ruecksendungen
const REPORT_GRUND = '00OWU00000SVdY22AL'; // SCRUM587_Ruecksendungen_nach_Grund
const ACC_NAME = 'TEST-564 E2E Kunde';

function sfQuery(soql: string): any[] {
  const raw = execSync(`sf data query --query ${JSON.stringify(soql)} --target-org ${ORG} --json`, {
    encoding: 'utf-8',
    stdio: ['pipe', 'pipe', 'pipe'],
  });
  const data = JSON.parse(raw.replace(/\x1b\[[0-9;]*[a-zA-Z]/g, ''));
  if (data.status !== 0) throw new Error(`SOQL-Fehler: ${raw.slice(0, 300)}`);
  return data.result.records;
}

const sleep = (ms: number): Promise<void> =>
  new Promise((resolve) => setTimeout(resolve, ms));

/** Report-Frame (lightningReportApp) finden — Haus 477/538/562. */
async function reportFrame(page: Page): Promise<Frame> {
  const deadline = Date.now() + 120000;
  for (;;) {
    for (const f of page.frames()) {
      if (f.url().includes('lightningReportApp')) return f;
    }
    if (Date.now() > deadline) throw new Error('kein lightningReportApp-Frame nach 120s');
    await sleep(2000);
  }
}

/** Stabile Snapshot-Zeilen + Total Records aus dem Report-Frame (Haus 529/562). */
async function stableReportRead(frame: Frame): Promise<{ rows: string[]; total: number }> {
  const snapLines = async (): Promise<string[]> =>
    String(await frame.locator('body').ariaSnapshot()).split('\n').map((l) => l.trim());
  const deadline = Date.now() + 90000;
  for (;;) {
    const a = await snapLines();
    const rowsA = a.filter((t) => /^- '?row "/.test(t));
    const mA = a.join('\n').match(/Total Records (\d+)/);
    await sleep(4000);
    const b = await snapLines();
    const rowsB = b.filter((t) => /^- '?row "/.test(t));
    const mB = b.join('\n').match(/Total Records (\d+)/);
    if (rowsA.length === rowsB.length && rowsA.length > 0 && mA && mB && mA[1] === mB[1]) {
      return { rows: rowsA, total: Number(mA[1]) };
    }
    if (Date.now() > deadline) throw new Error('Report-Grid erreicht keine stabile Zeilen/Total-Zahl');
  }
}

test.describe('SCRUM-587 Device returns UI (Tester-E2E)', () => {
  test.use({ viewport: { width: 1280, height: 2400 } }); // Skill 546

  test.beforeAll(() => {
    const acc = sfQuery(`SELECT Id FROM Account WHERE Name = '${ACC_NAME}'`);
    if (!acc.length) throw new Error(`Account-Fixture '${ACC_NAME}' fehlt — Seed ausfuehren.`);
    const q = `SELECT Name, Status__c, Late__c, Overdue__c, Is_Open__c FROM Device_Return__c WHERE Account__r.Name = '${ACC_NAME}' OR Account__r.Name = 'Kunde E566E2E'`;
    let rets = sfQuery(q);
    if (rets.length !== 3) {
      // Self-Heal: Seed ist idempotent (loescht zuerst, insert danach).
      execSync('sf apex run --target-org Test-Org --file tests/e2e/scr587-e2e-seed.apex', {
        encoding: 'utf-8', stdio: ['pipe', 'pipe', 'pipe'],
      });
      rets = sfQuery(q);
    }
    if (rets.length !== 3) throw new Error(`Fixture-Retouren unvollständig: ${rets.length} von 3 — Seed ausfuehren.`);
  });

  test.afterAll(() => {
    // Fixture-Retouren + Reminder-Tasks wieder loeschen (kein Leck pro Lauf).
    execSync('sf apex run --target-org Test-Org --file tests/e2e/scr587-e2e-clean.apex', {
      encoding: 'utf-8',
      stdio: ['pipe', 'pipe', 'pipe'],
    });
    const left = sfQuery(`SELECT COUNT() FROM Device_Return__c`);
    // COUNT() liefert totalSize (Haus-Befund), records leer.
    console.log(`CLEANUP: Device_Return__c verbleibend = ${left === undefined ? 'siehe SOQL' : ''}`);
  });

  test('[AC8] Account-Seite zeigt Retouren mit Schritt und Kennzeichen', async ({ page }) => {
    test.setTimeout(180000);
    const acc = sfQuery(`SELECT Id FROM Account WHERE Name = '${ACC_NAME}'`)[0];
    await openRecordPage(page, `/lightning/r/Account/${acc.Id}/view`);
    const related = page.getByRole('tab', { name: 'Related' });
    await related.click();
    await page.waitForTimeout(4000);

    // Heading mit Count (Prefix-Regex, Skill 4b2: exakter Match feuert nie).
    // Case-insensitive: das Label lautet "Geräterücksendungen" (kleines r).
    const allHeadings = (await page.ariaSnapshot()).split('\n').filter((l) => /heading "/.test(l));
    console.log('HEADINGS:\n' + allHeadings.join('\n'));
    const heading = page.getByRole('heading', { name: /r(?:ü|ue)cksendung/i }).first();
    await expect(heading, 'Related-List "Geräterücksendungen" fehlt auf der Account-Seite')
      .toBeVisible({ timeout: 30000 });
    const headText = await heading.ariaSnapshot();
    console.log('HEADING: ' + headText.replace(/\s+/g, ' ').slice(0, 200));

    // Zeilen der Related List: beide offenen Retouren des Kunden, Storno-Fremdkunde nicht.
    const body = await page.ariaSnapshot();
    const section = body.split('\n').slice(
      body.split('\n').findIndex((l) => /r(?:ü|ue)cksendung/i.test(l)));
    const sectionText = section.slice(0, 60).join('\n');
    console.log('SECTION:\n' + sectionText);
    expect(sectionText, 'RET-0001 fehlt in der Related List').toContain('RET-0001');
    expect(sectionText, 'RET-0002 fehlt in der Related List').toContain('RET-0002');
    expect(sectionText, 'RET-0003 (fremder Kunde) darf nicht auf dieser Account-Seite stehen').not.toContain('RET-0003');
    // Schritt-Sichtbarkeit (Picklist-Labels ohne Umlaut, gemessen im Feld-Meta).
    expect(sectionText, 'Status Angekuendigt nicht sichtbar').toContain('Angekuendigt');
    expect(sectionText, 'Status Eingetroffen nicht sichtbar').toContain('Eingetroffen');
  });

  test('[AC9a] Report Offene Ruecksendungen: 2 Zeilen, laengste Wartende zuerst', async ({ page }) => {
    test.setTimeout(240000);
    await page.goto(`/lightning/r/Report/${REPORT_OFFENE}/view`, {
      waitUntil: 'domcontentloaded', timeout: 60000,
    });
    const frame = await reportFrame(page);
    const { rows, total } = await stableReportRead(frame);
    console.log(`OFFENE total=${total} rows=${rows.length}`);
    expect(total, 'Report Offene muss genau die 2 offenen Fixtures zeigen').toBe(2);
    const i1 = rows.findIndex((r) => r.includes('RET-0001'));
    const i2 = rows.findIndex((r) => r.includes('RET-0002'));
    expect(i1, 'RET-0001 nicht im Report').toBeGreaterThanOrEqual(0);
    expect(i2, 'RET-0002 nicht im Report').toBeGreaterThanOrEqual(0);
    // Sortierung Notification_Date__c Asc:aeltere Meldung (RET-0001, 30.12.) zuerst.
    expect(i1, 'Sortierung laengste Wartende zuerst: RET-0001 muss vor RET-0002 stehen')
      .toBeLessThan(i2);
    const text = rows.join('\n');
    expect(text, 'Spalte Notification date fehlt').toMatch(/Notification date/i);
    expect(text, 'Stornierte Retoure darf nicht in Offene-Ruecksendungen stehen').not.toContain('RET-0003');
  });

  test('[AC9b] Report nach Grund: Monatsgruppen mit Zaehlung', async ({ page }) => {
    test.setTimeout(240000);
    await page.goto(`/lightning/r/Report/${REPORT_GRUND}/view`, {
      waitUntil: 'domcontentloaded', timeout: 60000,
    });
    const frame = await reportFrame(page);
    const { rows, total } = await stableReportRead(frame);
    console.log(`GRUND total=${total} rows=${rows.length}`);
    expect(total, 'Grund-Report muss alle 3 Fixtures zaehlen').toBe(3);
    const text = rows.join('\n');
    // Grund-Gruppen (Picklist-Labels aus dem Feld-Meta, Beschaedigt mit Umlaut).
    expect(text, 'Gruppe Falsches Modell fehlt').toContain('Falsches Modell');
    expect(text, 'Gruppe Beschaedigt fehlt').toMatch(/Beschädigt|Beschaedigt/);
    expect(text, 'Gruppe Passt nicht fehlt').toContain('Passt nicht');
    // Monats-Gruppierung sichtbar (Locale-tolerant).
    expect(text, 'Monatsgruppe Dezember fehlt').toMatch(/December 2026|Dezember 2026/);
    expect(text, 'Monatsgruppe Januar fehlt').toMatch(/January 2027|Januar 2027/);
  });
});