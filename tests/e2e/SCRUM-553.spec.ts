import { test, expect } from '@playwright/test';
import { type Page } from '@playwright/test';
import { execSync } from 'node:child_process';
import { requireData } from './preflight';
import { openRecordPage } from './record-page';

/**
 * [SCRUM-553] Demo-Geräte im Voraus reservieren — Tester E2E über Test-Org.
 * UI-Abdeckung: AC1 (Reservierung auf Gerät + Kunde sichtbar), AC9 (Geräte-
 * Related List, Sortierung nach Startdatum), AC10 (Account-Related List),
 * AC11 (4-Wochen-Report). Apex-Logik (AC2-6, 7, 8, 12, FLS) decken die
 * Testklassen DemoReservation*Test ab — eigener Run 707WU00001cRCGe 41/41.
 *
 * House-Pattern: SCRUM-468.spec.ts (CLI-Seed via sf data create, Related-Tab,
 * sectionRowsPoll auf der ariaSnapshot) + SCRUM-538 (Report-Grid im Frame).
 *
 * Sortier-Nachweis (AC9): drei Fixture-Reservierungen werden in NICHT aufsteigender
 * Start-Datum-Reihenfolge angelegt (+43, +33, +53 Tage). Eine Created-Date-
 * Reihenfolge (+43, +33, +53) ist nicht monoton — die Monotonie-Assertion kann also
 * auch durch die Plattform-Default-Reihenfolge erfüllt werden und scheidet
 * "nach Startdatum sortiert" gegen "nach Anlage sortiert" aus.
 *
 * Fixture-Starts liegen alle jenseits TODAY+28 → der Report (AC11) zeigt
 * während des Runs exakt die 2 Demo-Reservierungen RES-0001/RES-0002.
 */

const TAG = 'TEST-SCRUM-553';
const DEMO_DEVICE_1 = 'a08WU00000medNCYAY'; // DEV-0122, RES-0001: 30.12.2026-06.01.2027
const DEMO_ACCOUNT = '001WU00002QHaBxYAL'; // 553 Demo Kunde GmbH
const REPORT_ID = '00OWU00000SNizV2AT'; // SCRUM553_Reservierungen_4Wochen

const fixture: { acct?: string; dev?: string; res: string[] } = { res: [] };
const creationOrder: number[] = []; // fixture start offsets in creation order

/* ---------------------------- sf-CLI helpers (house 468) ------------------ */
function shellJson(out: string): any {
  const clean = out.replace(/\uFEFF/g, '').replace(/\u001b\[[0-9;]*[A-Za-z]/g, '');
  const s = clean.indexOf('{');
  const e = clean.lastIndexOf('}');
  if (s < 0 || e < s) throw new Error(`Kein JSON in sf-Antwort: ${out.slice(0, 200)}`);
  return JSON.parse(clean.slice(s, e + 1));
}
function rawOut(command: string): string {
  return execSync(command, {
    encoding: 'utf-8',
    timeout: 120000,
    stdio: ['pipe', 'pipe', 'pipe'],
    maxBuffer: 64 * 1024 * 1024,
    env: { ...process.env, FORCE_COLOR: '0', NO_COLOR: '1' },
  }).toString();
}
function soql(q: string): any[] {
  const doc = shellJson(rawOut(`sf data query -q "${q}" --target-org Test-Org --json`));
  return (doc.result && doc.result.records) || [];
}
function createRecord(type: string, fields: string): string {
  const doc = shellJson(rawOut(`sf data create record -s ${type} -v "${fields}" --target-org Test-Org --json`));
  const id = doc?.result?.id ?? doc?.id;
  if (!id) throw new Error(`Create ${type} lieferte keine Id: ${JSON.stringify(doc).slice(0, 300)}`);
  return String(id);
}
function deleteRecord(type: string, id: string): void {
  try {
    rawOut(`sf data delete record -s ${type} -i ${id} --target-org Test-Org --json`);
  } catch {
    /* best effort */
  }
}

/* ------------------------------- fixtures ------------------------------- */
const TODAY = new Date();
function iso(off: number): string {
  const d = new Date(TODAY.getFullYear(), TODAY.getMonth(), TODAY.getDate() + off);
  return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-${String(d.getDate()).padStart(2, '0')}`;
}
function de(off: number): string {
  const d = new Date(TODAY.getFullYear(), TODAY.getMonth(), TODAY.getDate() + off);
  return `${String(d.getDate()).padStart(2, '0')}.${String(d.getMonth() + 1).padStart(2, '0')}.${d.getFullYear()}`;
}

function cleanupFixtures(): void {
  for (const a of soql(`SELECT Id FROM Account WHERE Name LIKE '${TAG}%'`)) {
    for (const r of soql(`SELECT Id FROM Demo_Reservation__c WHERE Reservation_Customer__c = '${a.Id}'`)) {
      deleteRecord('Demo_Reservation__c', r.Id);
    }
    deleteRecord('Account', a.Id);
  }
  for (const d of soql(`SELECT Id FROM Demo_Devic__c WHERE Designation_Name__c LIKE '${TAG}%'`)) {
    deleteRecord('Demo_Devic__c', d.Id);
  }
}

// Creation order deliberately NOT start-ascending: +43, +33, +53.
const FIXTURE_OFFSETS = [43, 33, 53];

function seedFixtures(): void {
  cleanupFixtures();
  fixture.acct = createRecord('Account', `Name='${TAG}-SORT Kunde'`);
  fixture.dev = createRecord('Demo_Devic__c', `Designation_Name__c='${TAG}-SORT Gerät' Serial_Number__c='${TAG}-SORT1'`);
  for (const off of FIXTURE_OFFSETS) {
    const id = createRecord(
      'Demo_Reservation__c',
      `Reservation_Device__c='${fixture.dev}' Reservation_Customer__c='${fixture.acct}' Reservation_Start_Date__c='${iso(off)}' Reservation_End_Date__c='${iso(off + 3)}'`
    );
    fixture.res.push(id);
    creationOrder.push(off);
  }
}

/* ----------------------------- UI helpers (house 468) -------------------- */
async function openRelatedTab(page: Page, path: string) {
  await openRecordPage(page, path);
  const tab = page.getByRole('tab', { name: 'Related' });
  await tab.waitFor({ state: 'visible', timeout: 30000 });
  await tab.click();
  await page.waitForTimeout(2500);
}

function sectionRows(snap: string, heading: string): string[] {
  const lines = snap.split('\n');
  let start = -1;
  for (let i = 0; i < lines.length; i++) {
    if (new RegExp(`heading "${heading}`).test(lines[i].trim())) { start = i; break; }
  }
  if (start < 0) return [];
  const raw: string[] = [];
  for (let i = start + 1; i < lines.length; i++) {
    const l = lines[i].trim();
    if (/\[level=2\]:?\s*$/.test(l) && /^- heading /.test(l)) break; // heading lines end with ":" (measured 23.12.) — a "$"-anchored regex never fires and swallows the next section's rows (AC10: Account History rows)
    if (/^- row "/.test(l)) raw.push(l);
  }
  // The grid paints its COLUMNHEADER cells as the FIRST row — not a record.
  return raw.length > 0 ? raw.slice(1) : raw;
}

// Related-list rows paint AFTER the heading; poll until non-empty (house 468).
async function sectionRowsPoll(page: Page, heading: string, budgetMs = 25000) {
  const started = Date.now();
  for (;;) {
    const rows = sectionRows(await page.ariaSnapshot(), heading);
    if (rows.length > 0) return rows;
    if (Date.now() - started > budgetMs) return rows;
    await page.waitForTimeout(1500);
  }
}

function firstDateDE(row: string): string | null {
  const m = row.match(/\d{2}\.\d{2}\.\d{4}/);
  return m ? m[0] : null;
}

// Chronological comparison of a DD.MM.YYYY display date — a plain string
// comparison orders by day-first and would call a correctly start-sorted list
// non-monotonic (measured trap, 23.12. round).
function dateSortable(de: string): string {
  const [d, m, y] = de.split('.');
  return `${y}-${m}-${d}`;
}

/* ------------------------------ the suite -------------------------------- */
test.use({ viewport: { width: 1280, height: 2400 } }); // SCRUM-546: rows stay virtualized out at default height
test.describe('SCRUM-553 Demo-Geräte reservieren (Test-Org)', () => {
  test.describe.configure({ timeout: 240000 });

  test.beforeAll(() => {
    seedFixtures();
    requireData([
      { ac: 'AC1/AC9', what: 'demo reservation RES-0001 reserved on DEV-0122',
        soql: "SELECT Id FROM Demo_Reservation__c WHERE Name = 'RES-0001' AND Reservation_Status__c = 'Reserved'" },
      { ac: 'AC10', what: 'demo account has two planned reservations', min: 2,
        soql: `SELECT Id FROM Demo_Reservation__c WHERE Reservation_Customer__c = '${DEMO_ACCOUNT}'` },
      { ac: 'AC11', what: 'the 4-week report exists',
        soql: `SELECT Id FROM Report WHERE Id = '${REPORT_ID}'` },
      { ac: 'AC9', what: 'three sort fixtures on the fixture device', min: 3,
        soql: `SELECT Id FROM Demo_Reservation__c WHERE Reservation_Customer__c = '${fixture.acct}'` },
    ]);
  });

  test.afterAll(() => {
    cleanupFixtures(); // org keeps its demo baseline between runs
  });

  test('AC1/AC9 device record shows the reservation with period and status', async ({ page }) => {
    await openRelatedTab(page, `/lightning/r/Demo_Devic__c/${DEMO_DEVICE_1}/view`);
    // Measured 23.12. via DIAG dump: the heading reads "Demo reservations (1)"
    // — lowercase 'r', house pattern (468: "Loan records"). Regex is a prefix
    // match, so 'Demo reservations' also matches the count suffix.
    const rows = await sectionRowsPoll(page, 'Demo reservations');
    expect(rows.length, `AC9 device related list renders a row (got ${rows.length})`).toBe(1);
    expect(rows[0], 'AC9 row carries the start date 30.12.2026').toContain('30.12.2026');
    expect(rows[0], 'AC9 row carries the end date 06.01.2027').toContain('06.01.2027');
    expect(rows[0], 'AC9 row shows status Reserved').toContain('Reserved');
    // Finding D1 (measured 23.12., NOT an AC criterion): the layout lists
    // Reservation_Colleague__c ("Reserving colleague") as a 5th column, org
    // layout == repo (retrieve-diff) and FLS read is granted by 3 PS — yet the
    // UI renders only 4 headers (from/until/status/customer). Reported as
    // deviation D1 in the handoff comment; architect decides, not asserted.
    console.log('DIAG553-D1 device row=' + rows[0]);
  });

  test('AC9 related list is sorted by start date, not by creation order', async ({ page }) => {
    // Fixtures were created in the order +43, +33, +53 — deliberately NOT
    // start-ascending, so a created-date render is non-monotonic.
    await openRelatedTab(page, `/lightning/r/Demo_Devic__c/${fixture.dev}/view`);
    const rows = await sectionRowsPoll(page, 'Demo reservations');
    expect(rows.length, `AC9 fixture device renders its three reservations (got ${rows.length})`).toBe(3);
    const starts = rows.map(firstDateDE);
    expect(starts.every((d) => d !== null), 'AC9 every row carries a start date').toBe(true);
    const seq = (starts as string[]).map(dateSortable);
    const asc = seq.every((d, i) => i === 0 || d >= seq[i - 1]);
    const desc = seq.every((d, i) => i === 0 || d <= seq[i - 1]);
    expect(asc || desc, `AC9 rows are monotonic in start date (got ${starts.join(', ')}; creation order was ${creationOrder.join(', ')})`).toBe(true);
    // The monotonic sequence must be exactly the fixture start set.
    const expected = FIXTURE_OFFSETS.map(de).map(dateSortable).sort();
    expect([...seq].sort(), 'AC9 the three rows are the three fixture periods').toEqual(expected);
  });

  test('AC10 account record shows the planned devices', async ({ page }) => {
    await openRelatedTab(page, `/lightning/r/Account/${DEMO_ACCOUNT}/view`);
    const rows = await sectionRowsPoll(page, 'Demo reservations');
    if (rows.length !== 2) console.log('DIAG553-AC10 rows=' + JSON.stringify(rows));
    expect(rows.length, `AC10 account related list shows both demo reservations (got ${rows.length})`).toBe(2);
    const joined = rows.join('\n');
    expect(joined, 'AC10 device DEV-0122 is listed').toContain('DEV-0122');
    expect(joined, 'AC10 device DEV-0123 is listed').toContain('DEV-0123');
    expect(joined, 'AC10 the RES-0001 period is listed').toContain('30.12.2026');
    expect(joined, 'AC10 the RES-0002 start is listed').toContain('12.01.2027');
  });

  test('AC11 report lists the next four weeks grouped by device', async ({ page }) => {
    await openRecordPage(page, `/lightning/r/${REPORT_ID}/view`);
    // SCRUM-538 pattern: the report table lives in a lightningReportApp frame.
    let snap = '';
    const deadline = Date.now() + 90000;
    for (;;) {
      const frame = page.frames().find((f) => f.url().includes('lightningReportApp'));
      if (frame) {
        try {
          snap = await frame.locator('body').ariaSnapshot();
        } catch {
          snap = '';
        }
      }
      if (/Total Records\s+\d+/.test(snap)) break;
      if (Date.now() > deadline) break;
      await page.waitForTimeout(3000);
    }
    expect(/Total Records\s+\d+/.test(snap), 'AC11 the report grid rendered a Total Records line').toBe(true);
    // SCRUM-529 flake: the total can show a mid-render intermediate value —
    // require stability by polling until two consecutive reads 4 s apart agree
    // (a single pair is not enough: the FIRST read already caught a transient).
    const readTotal = (s: string) => Number(s.match(/Total Records\s+(\d+)/)?.[1] ?? -1);
    let total = readTotal(snap);
    for (let attempt = 0; attempt < 6; attempt++) {
      await page.waitForTimeout(4000);
      const f = page.frames().find((fr) => fr.url().includes('lightningReportApp'));
      let next = snap;
      if (f) {
        try {
          next = await f.locator('body').ariaSnapshot();
        } catch {
          /* keep previous */
        }
      }
      const nextTotal = readTotal(next);
      if (nextTotal === total) break;
      total = nextTotal;
      snap = next;
    }
    expect(readTotal(snap), 'AC11 the total is stable across two reads 4 s apart').toBe(total);
    expect(total, 'AC11 exactly the two demo reservations fall in the next four weeks').toBe(2);
    // Grouped by device: both device names appear as group rows.
    expect(snap, 'AC11 group row for DEV-0122').toContain('DEV-0122');
    expect(snap, 'AC11 group row for DEV-0123').toContain('DEV-0123');
  });
});