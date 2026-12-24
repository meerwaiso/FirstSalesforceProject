import { test, expect, Page, Frame } from '@playwright/test';
import { execSync } from 'child_process';

/**
 * SCRUM-560 — Besuchsinformation: E2E-Verifikation in Test-Org.
 *
 * UI-Abdeckung hier:
 *  - AC1: Account-Seite zeigt die Sektion „Besuchsinformation" mit den vier
 *    User-Feldern (Anmeldung erforderlich, Ansprechpartner:in für die
 *    Anmeldung, Schutzausrüstung erforderlich, Ankunftshinweis) — die
 *    Lightning-Details rendern die Classic-Layout-Sektion (Haus 4b/529).
 *  - AC5: Report „SCRUM560_Kunden_Mit_Anmeldepflicht" (Id
 *    00OWU00000SOJe52AH, deploy 2026-12-24) — Total Records trifft den SOQL-
 *    Zaehler aller Accounts mit Besuch_Anmeldung_Erforderlich__c = true exakt
 *    (timeFrameFilter All-Zeit, Haus 532/555), Fixture Alpha ist in der Liste,
 *    Fixture Beta (Anmeldung=false) ist ES NICHT (Filter-Gegenprobe).
 *
 * AC2/AC3/AC4/AC6/AC7 + Guard: Apex (AccountVisitInfoTest / SCRUM560FlsTest) —
 * eigene Laeufe, Ergebnisse im Jira-Kommentar/PR.
 *
 * Fixtures: tests/e2e/scr560-e2e-seed.apex (frische Namen pro Lauf, Prefix
 * TEST-560-E2E-<stamp>; Alpha mit vollstaendiger Besuchsinformation, Beta
 * ohne Anmeldung). Cleanup: scr560-e2e-clean.apex (afterAll).
 *
 * Auth: frontdoor.jsp-Exchange in globalSetup (tests/e2e/auth.setup.ts),
 * storageState — KEIN Login-Formular-Fill, KEIN sid-Cookie (Pflicht-Regel).
 * Kein networkidle auf Lightning (verboten) — domcontentloaded + Pollen.
 */

const ORG = 'Test-Org';
const REPORT_ID = '00OWU00000SOJe52AH'; // SCRUM560_Kunden_Mit_Anmeldepflicht (Test-Org)
const SEED_FILE = 'tests/e2e/scr560-e2e-seed.apex';
const CLEAN_FILE = 'tests/e2e/scr560-e2e-clean.apex';

function shellJson(out: string): any {
  const clean = out.replace(/\uFEFF/g, '').replace(/\u001b\[[0-9;]*[A-Za-z]/g, '');
  const start = clean.indexOf('{');
  const end = clean.lastIndexOf('}');
  if (start < 0 || end < start) throw new Error(`Kein JSON in sf-Antwort: ${out.slice(0, 200)}`);
  return JSON.parse(clean.slice(start, end + 1));
}

function rawOut(command: string): string {
  return execSync(command, {
    encoding: 'utf-8', timeout: 120000, stdio: ['pipe', 'pipe', 'pipe'],
    maxBuffer: 16 * 1024 * 1024,
    env: { ...process.env, FORCE_COLOR: '0', NO_COLOR: '1' },
  });
}

function soqlCount(q: string): number {
  const doc = shellJson(rawOut(`sf data query -q ${JSON.stringify(q)} --target-org ${ORG} --json`));
  return doc.result?.totalSize ?? 0;
}

/* --------------------------------- Fixtures ---------------------------------- */

interface Fixtures { pre: string; alpha: string; beta: string; }
let fx: Fixtures;

test.beforeAll(() => {
  const out = rawOut(`sf apex run --file ${SEED_FILE} --target-org ${ORG}`);
  // NICHT auf die Readback-Kommentarzeile im Seed-File matchen (die enthaelt
  // Platzhalter '...') — nur die echte USER_DEBUG-Zeile mit 001-Ids.
  const m = out.match(/DEBUG\|SCR560-E2E-SEEDED pre=(TEST-\S+) alpha=(001\S+) beta=(001\S+)/);
  if (!m) throw new Error(`Seed-Readback nicht gefunden. Output: ${out.slice(-800)}`);
  fx = { pre: m[1], alpha: m[2], beta: m[3] };
  // Preflight: beide Fixtures existieren mit der erwarteten Anmeldung (Haus 467)
  expect(soqlCount(`SELECT Id FROM Account WHERE Id = '${fx.alpha}' AND Besuch_Anmeldung_Erforderlich__c = true`),
    'AC5-Fixture Alpha fehlt/flaggt nicht').toBe(1);
  expect(soqlCount(`SELECT Id FROM Account WHERE Id = '${fx.beta}' AND Besuch_Anmeldung_Erforderlich__c = false`),
    'AC5-Gegenfixture Beta flaggt nicht').toBe(1);
});

test.afterAll(() => {
  try {
    rawOut(`sf apex run --file ${CLEAN_FILE} --target-org ${ORG}`);
    const rest = soqlCount(`SELECT COUNT() FROM Account WHERE Name LIKE 'TEST-560-E2E%'`);
    console.log(`SCR560-E2E-AFTERCLEAN rest-e2e-accounts=${rest}`);
    expect(rest, 'afterAll-Sweep laesst E2E-Fixture-Accounts zurueck').toBe(0);
  } catch (e) {
    console.log('afterAll-Cleanup fehlgeschlagen (manuell sweepen!): ' + String(e).slice(0, 300));
  }
});

/* --------------------------- Record-Page (AC1) -------------------------------- */

/** Record-Page oeffnen, Shell abwarten, Details-Tab aktivieren (House 4b/529). */
async function openRecordDetails(page: Page, recordId: string): Promise<void> {
  await page.goto(`/lightning/r/Account/${recordId}/view`, { waitUntil: 'domcontentloaded' });
  await page.locator('.slds-global-header, one-appnav').first()
    .waitFor({ state: 'visible', timeout: 60000 });
  const details = page.getByRole('tab', { name: 'Details' });
  await details.waitFor({ state: 'visible', timeout: 30000 });
  await details.click();
  await page.waitForTimeout(2500);
}

/**
 * Page-Aria-Snapshot pollen, bis ein Needle auftaucht (der Record-Body liegt
 * in geschlossenen Shadow Roots — nur page.ariaSnapshot() sieht die Sektion,
 * House 4b2/529).
 */
async function snapshotUntil(page: Page, needle: RegExp, budgetMs = 30000): Promise<string> {
  const deadline = Date.now() + budgetMs;
  let snap = '';
  for (;;) {
    snap = await page.ariaSnapshot();
    if (needle.test(snap)) return snap;
    if (Date.now() > deadline) {
      throw new Error(`Aria-Snapshot enthaelt nach ${budgetMs / 1000}s nicht ${needle}`);
    }
    await page.waitForTimeout(1500);
  }
}

test.describe('SCRUM-560 Besuchsinformation', () => {
  // Lazy Report-Grid braucht mehr als die 30 s Default (House 477/506/529)
  test.setTimeout(240000);

  test('AC1: Account-Seite zeigt die Sektion Besuchsinformation mit den vier Angaben', async ({ page }) => {
    await openRecordDetails(page, fx.alpha);
    // Sektions-Heading (Classic-Layout-Section „Besuchsinformation")
    const snap = await snapshotUntil(page, /Besuchsinformation/);
    // Die vier User-Feld-Labels sind auf der Seite(praesent) — Labels exakt
    // aus der Feld-Metadaten (Deploy 2026-12-24):
    for (const label of [
      'Anmeldung erforderlich',
      'Ansprechpartner:in für die Anmeldung',
      'Schutzausrüstung erforderlich',
      'Ankunftshinweis',
    ]) {
      expect(snap.includes(label),
        `AC1: Feld-Label „${label}" fehlt auf der Account-Seite`).toBe(true);
    }
    // System-Nachweis ist mitgerendert (Readonly im Layout)
    expect(snap.includes('Besuchsinformation geändert am'),
      'AC1/AC3: Nachweis-Feld „Besuchsinformation geändert am" fehlt').toBe(true);
    // Fixture-Wert ist sichtbar (Ankunfts-Hinweis aus dem Seed)
    expect(snap.includes('Parkplatz P2'),
      'AC1: erfasster Ankunftshinweis-Wert fehlt auf der Seite').toBe(true);
  });

  test('AC5: Report listet genau die Kunden mit Anmeldepflicht — Alpha drin, Beta raus', async ({ page }) => {
    const frame = await openReportFrame(page);
    // Ground Truth: alle Accounts mit Anmeldung=true (All-Zeit-Sicht)
    const groundTruth = soqlCount(
      `SELECT COUNT() FROM Account WHERE Besuch_Anmeldung_Erforderlich__c = true`);
    expect(groundTruth, 'Ground Truth 0 Accounts mit Anmeldepflicht — AC5 unverifiziert').toBeGreaterThan(0);
    const total = await stableTotal(frame);
    expect(total, `Report-Total ${total} != Ground Truth ${groundTruth}`).toBe(groundTruth);
    // Filter-Gegenprobe: Alpha (Anmeldung=true) ist in der Liste,
    // Beta (Anmeldung=false) ist ES NICHT.
    const txt = await frameTextStable(frame, fx.pre + '-Alpha');
    expect(txt.includes(fx.pre + '-Alpha'),
      'AC5: Fixture Alpha (Anmeldung=true) fehlt im Report').toBe(true);
    const bodyTxt = await frame.locator('body').innerText();
    expect(bodyTxt.includes(fx.pre + '-Beta'),
      'AC5: Fixture Beta (Anmeldung=false) darf NICHT im Report stehen').toBe(false);
    // Die vier AC5-Spalten sind present (Labels aus Feld-Metadaten)
    for (const col of [
      'Account Name',
      'Ansprechpartner:in für die Anmeldung',
      'Schutzausrüstung erforderlich',
      'Besuchsinformation geändert am',
    ]) {
      expect(bodyTxt.includes(col), `AC5: Spalte „${col}" fehlt im Report`).toBe(true);
    }
  });
});

/* --------------------------- Report-Frame (House 477/506/529) ------------------ */

async function openReportFrame(page: Page): Promise<Frame> {
  await page.goto(`/lightning/r/Report/${REPORT_ID}/view`, { waitUntil: 'domcontentloaded', timeout: 60000 });
  await page.locator('.slds-global-header, one-appnav').first()
    .waitFor({ state: 'visible', timeout: 60000 }).catch(() => {});
  const deadline = Date.now() + 120000;
  for (;;) {
    const frame = page.frames().find((fr) => fr.url().includes('lightningReportApp'));
    if (frame) {
      await frame.waitForLoadState('domcontentloaded').catch(() => {});
      await frame.locator('body').waitFor({ state: 'attached', timeout: 30000 }).catch(() => {});
      await page.waitForTimeout(6000);
      return frame;
    }
    if (Date.now() > deadline) throw new Error('Report-Frame (lightningReportApp) nicht aufgetaucht');
    await page.waitForTimeout(1000);
  }
}

/** Total Records erst bei Stabilität lesen (SCRUM-529: Mittelwert beim Rendern). */
async function stableTotal(frame: Frame): Promise<number> {
  const read = async (): Promise<number> => {
    const txt = await frame.locator('body').innerText();
    const m = txt.match(/Total Records\s*\n?\s*(\d+)/);
    return m ? Number(m[1]) : -1;
  };
  let a = await read();
  for (let i = 0; i < 10; i++) {
    await frame.page().waitForTimeout(4000);
    const b = await read();
    if (b === a && b >= 0) return b;
    a = b;
  }
  throw new Error(`Total Records nicht stabil (letzter Wert ${a})`);
}

/** Frame-Text pollen, bis ein Needle (Fixture-Name) auftaucht — Zeilen painten
 *  verzögert (Haus 451/507). Gibt den Text zurueck, auch wenn der Needle nie
 *  kommt ( dann assertet der Aufrufer auf Abwesenheit/Anwesenheit). */
async function frameTextStable(frame: Frame, needle: string, budgetMs = 30000): Promise<string> {
  const deadline = Date.now() + budgetMs;
  let txt = '';
  for (;;) {
    txt = await frame.locator('body').innerText();
    if (txt.includes(needle)) return txt;
    if (Date.now() > deadline) return txt;
    await frame.page().waitForTimeout(2000);
  }
}