import { test, expect } from '@playwright/test';
import { execSync } from 'child_process';
import path from 'path';

/**
 * [SCRUM-544] DSGVO-Löschprozess — AK7: die zwei DPO-Reports als Playwright E2E.
 *
 * Session: frontdoor.jsp globalSetup (auth/storage-state.json), baseURL from
 * org.ts (never hardcoded). Network never networkidle on Lightning.
 *
 * AK7 verlangt zwei Listen für den Datenschutzbeauftragten:
 *   Report 1 «SCRUM-544 Offene Loeschanfragen (DPO)»  00OWU00000SJdf62AD
 *     — offene Anfragen mit Eingangsdatum + 30-Tage-Fälligkeit.
 *   Report 2 «SCRUM-544 Loeschungen 12 Monate (DPO)»  00OWU00000SJdf52AD
 *     — Löschungen der letzten 12 Monate mit Eingangsdatum, Ausführungsdatum
 *       und ausführendem Prozess (AK5-Nachweis), gelöschte Werte nirgends.
 *
 * Report-IDs wurden am 2026-12-19 über die Analytics-API gegen Test-Org
 * aufgelöst (GET /analytics/reports + /describe → attributes.reportName). Tooling-SOQL
 * auf Report ist in dieser Org INVALID_TYPE (gemessen), daher der API-Weg. Die IDs
 * sind org-spezifisch: bei Org-Neuerstellung neu auflösen (Haus-Pattern SCRUM-378
 * hardcodet seine Report-ID ebenfalls).
 *
 * Fixtures (TEST-SCRUM-544-*, geseedet via tests/e2e/scr544-seed.apex in beforeAll,
 * Sweep am Anfang → idempotent über Runs):
 *   OFFEN  Status=Offen (Trigger setzt ihn beim Setzen von Datum), Fälligkeit +30
 *          -> NUR in Report 1.
 *   GEL    Status=Geloescht, Ausgefuehrt_Am=now, Prozess=Automatisch (Post-Batch-
 *          Zustand direkt gesetzt — die Batch-Korrektheit deckt die Apex-Regression
 *          ac3/ac5 ab; der Report-E2E braucht eine findbare Geloescht-Zeile)
 *          -> NUR in Report 2.
 * Namen bleiben erhalten (keine Batch-Anonymisierung), damit die Zeilen findbar sind.
 *
 * Locators: Summary-Report mit Grouping rendert Details Zeilen; wir warten auf den
 * Fixture-Text als Daten-geladen-Signal und lesen Werte über getByText (robust
 * gegen td-vs-ARIA-Differenzen), nie über networkidle.
 */

const ORG = 'Test-Org';
const REPORT_OFFEN = '00OWU00000SJdf62AD';
const REPORT_LOESCHUNGEN = '00OWU00000SJdf52AD';
const FIXTURE_OFFEN = 'TEST-SCRUM-544-OFFEN';
const FIXTURE_GEL = 'TEST-SCRUM-544-GEL';

const DAY_MS = 86_400_000;
const isoOf = (offsetDays: number) =>
  new Date(Date.now() + offsetDays * DAY_MS).toISOString().slice(0, 10);
// Lightning rendert Datum im UI-Locale: DD.MM.YYYY with ZERO-PADDED month/day.
// The ISO slice already zero-pads, so use the segments verbatim — Number() would
// turn "01" into "1" and miss the rendered "18.01.2027" (measured 2026-12-19:
// the +30d Faelligkeit landed in a single-digit month and the unpadded assert
// read 0 while the report clearly showed 18.01.2027).
const rendered = (iso: string) => {
  const [year, month, day] = iso.split('-');
  return `${day}.${month}.${year}`;
};

function soql(query: string) {
  const out = execSync(
    `sf data query --query "${query}" --target-org ${ORG} --json 2>/dev/null || true`,
    { env: { ...process.env, FORCE_COLOR: '0' } },
  ).toString();
  try {
    const answer = JSON.parse(out.slice(out.indexOf('{'), out.lastIndexOf('}') + 1));
    if (!answer.result) throw new Error(`No result in sf answer: ${out}`);
    return answer.result;
  } catch (e) {
    throw new Error(`sf answer not JSON: ${e} | raw=${JSON.stringify(out)}`);
  }
}

function shell(command: string) {
  execSync(`${command} 2>/dev/null || true`, { stdio: ['pipe', 'pipe', 'pipe'] });
}

async function ensureFixtures() {
  // Der Seed-Apex sweep't alte TEST-SCRUM-544-* Records und legt beide Fixtures
  // fresh an (Sweep am Anfang → idempotent). Datetime-Feld (Ausgefuehrt_Am) lässt
  // sich via `sf data create record` nicht sauber setzen (Space im Wert) → Apex-File.
  const seedPath = path.resolve(__dirname, 'scr544-seed.apex');
  shell(`sf apex run --file ${seedPath} --target-org ${ORG}`);

  // Precondition read-back from the org (falsifiable, never assumed):
  // exactly one OFFEN fixture with Status=Offen, one GEL fixture with Status=Geloescht.
  const rows = soql(
    `SELECT LastName, Loeschanfrage_Status__c, Loeschung_Ausgefuehrt_Am__c FROM Contact WHERE LastName LIKE 'TEST-SCRUM-544%'`,
  );
  const offen = rows.records.filter((r: any) => r.LastName === FIXTURE_OFFEN);
  const gel = rows.records.filter((r: any) => r.LastName === FIXTURE_GEL);
  expect(offen.length, 'OPEN fixture must exist').toBe(1);
  expect(offen[0].Loeschanfrage_Status__c, 'OPEN fixture must be Status=Offen').toBe('Offen');
  expect(gel.length, 'ERASED fixture must exist').toBe(1);
  expect(gel[0].Loeschanfrage_Status__c, 'ERASED fixture must be Status=Geloescht').toBe('Geloescht');
  expect(gel[0].Loeschung_Ausgefuehrt_Am__c, 'ERASED fixture must carry execution timestamp').toBeTruthy();
}

/** Wait for the Lightning report iframe (legacy report app) and return its Frame. */
async function reportFrame(page: any) {
  await page.waitForSelector('.slds-global-header, one-appnav', { timeout: 60000 });
  await page.waitForLoadState('domcontentloaded');
  await page.waitForFunction(() => document.querySelectorAll('iframe').length > 0, null, {
    timeout: 60000,
  });
  const deadline = Date.now() + 60000;
  for (;;) {
    const f = page.frames().find((fr: any) => fr.url().includes('lightningReportApp'));
    if (f) return f;
    if (Date.now() > deadline) throw new Error('report iframe never appeared');
    await page.waitForTimeout(500);
  }
}

test.describe('[SCRUM-544] AK7 DPO-Loeschlisten', () => {
  test.setTimeout(240000); // lazy report grids need more than the 30 s default.

  test.beforeAll(async () => {
    await ensureFixtures();
  });

  test.afterAll(async () => {
    // Hygiene: this spec owns the TEST-SCRUM-544-* namespace. The seed sweeps at
    // the START of each run, but without teardown the LAST run's fixtures + their
    // accounts would leak into the org. Delete both (children before parents).
    const contacts = soql(`SELECT Id FROM Contact WHERE LastName LIKE 'TEST-SCRUM-544%'`);
    for (const r of contacts.records) {
      shell(`sf data delete record --sobject Contact --record-id ${r.Id} --target-org ${ORG}`);
    }
    const accounts = soql(`SELECT Id FROM Account WHERE Name LIKE 'TEST-SCRUM-544%'`);
    for (const a of accounts.records) {
      shell(`sf data delete record --sobject Account --record-id ${a.Id} --target-org ${ORG}`);
    }
  });

  test('Report 1 (offene Anfragen) lists the OPEN fixture with Eingang + Faelligkeit; ERASED is excluded', async ({ page }) => {
    await page.goto(`/lightning/r/Report/${REPORT_OFFEN}/view`);
    const frame = await reportFrame(page);

    // Data-loaded signal: the OPEN fixture row renders.
    await frame.getByText(FIXTURE_OFFEN).first().waitFor({ state: 'visible', timeout: 60000 });

    // AK7: Eingangsdatum + 30-Tage-Fälligkeit are readable on the row.
    // OFFEN fixture: Datum = today, Faellig = today+30 (formula).
    const today = rendered(isoOf(0));
    const due = rendered(isoOf(30));
    expect(await frame.getByText(today).count(), 'Eingangsdatum (today) must render').toBeGreaterThan(0);
    expect(await frame.getByText(due).count(), 'Faelligkeit (+30d) must render').toBeGreaterThan(0);

    // Negative: the ERASED fixture is not an open request -> absent from Report 1.
    await expect(frame.getByText(FIXTURE_GEL)).toHaveCount(0);
  });

  test('Report 2 (Loeschungen 12 Monate) lists the ERASED fixture with Eingang + Ausgefuehrt + Prozess; OPEN is excluded', async ({ page }) => {
    await page.goto(`/lightning/r/Report/${REPORT_LOESCHUNGEN}/view`);
    const frame = await reportFrame(page);

    // Data-loaded signal: the ERASED fixture row renders.
    await frame.getByText(FIXTURE_GEL).first().waitFor({ state: 'visible', timeout: 60000 });

    // AK7 + AK5 proof fields: ausfuehrender Prozess is readable on the row.
    expect(await frame.getByText('Automatisch').count(), 'ausfuehrender Prozess must render').toBeGreaterThan(0);
    // Eingangsdatum of the ERASED fixture = today-35 (date field, DD.MM.YYYY).
    const eingang = rendered(isoOf(-35));
    expect(await frame.getByText(eingang).count(), 'Eingangsdatum must render').toBeGreaterThan(0);
    // Ausfuehrungsdatum = today (Date/Time; substring match tolerates the time part).
    const ausgefuehrt = rendered(isoOf(0));
    expect(await frame.getByText(ausgefuehrt).count(), 'Ausfuehrungsdatum must render').toBeGreaterThan(0);

    // Negative: the OPEN fixture is not an erasure -> absent from Report 2.
    await expect(frame.getByText(FIXTURE_OFFEN)).toHaveCount(0);
  });
});