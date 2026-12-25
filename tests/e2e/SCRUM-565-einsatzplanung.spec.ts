import { test, expect, type Page, type Frame } from '@playwright/test';
import { execSync } from 'node:child_process';
import path from 'node:path';

/**
 * [SCRUM-565] Einsatzplanung — E2E-Abdeckung der UI-seitigen Kriterien.
 *
 * Geprüft (DOM/Report-Live-Reads, keine SOQL-Only-Beweise):
 *  - AC14: Fall-Record-Page zeigt den nächsten Einsatz (Datum + Techniker).
 *  - AC7:  Report "Einsatz_Neuplanung" rendert die Umbuchungsliste (Fixture)
 *          + Sortierung (SLA aufsteigend, Gleichstand Dringlich vor Normal).
 *  - AC16: Report "Einsatz_Monat" rendert die Monatsübersicht (Gruppen + Total).
 *  - Record-Page-Felder: Status/SLA-Endtermin auf der Einsatz-Record-Page.
 *  - Placement (PR #310): Vorschlags-Karte auf der Rich Page + Tab
 *    "Meine Einsaetze" unter /lightning/n/.
 *
 * FIXTURE-SEED: tests/e2e/probes/SCRUM565_seed.apex (idempotent, via sf apex run).
 * DOM-Fakten (geprobe 25.12.2026, Test-Org):
 *  - Report rendert im Frame mit url-Teilerhalt; Zeilen via innerText des Frames.
 *  - Case-Page: Tabs Activity|Details|Chatter, Related-List "Technikerbesuche (Fall)".
 *  - Placement (PR #310, Befund T-565-1 aufgelöst): Die Einsatz-Record-Page rendert
 *   JETZT die Rich Page (actionOverride) mit Detail-Feldern UND der Karte
 *    "Techniker-Vorschlaege"; der Tab Meine_Einsaetze rendert c-meine-einsaetze
 *    unter /lightning/n/Meine_Einsaetze (/lightning/t/ leitet auf Home um).
 */

const REPORT_NEUPLANUNG = '00OWU00000SPFVD2A5';
const REPORT_MONAT = '00OWU00000SPFVC2A5';
const FIXTURE_KUNDE = 'TEST-SCRUM565-E2E-Kunde';

/* ------------------------- sf-CLI helpers (house, wie SCRUM-428) ---------- */

function shellJson(out: string): any {
  const clean = out.replace(/\uFEFF/g, '').replace(/\u001b\[[0-9;]*[A-Za-z]/g, '');
  const start = clean.indexOf('{');
  const end = clean.lastIndexOf('}');
  if (start < 0 || end < start) throw new Error(`Kein JSON in sf-Antwort: ${out.slice(0, 200)}`);
  return JSON.parse(clean.slice(start, end + 1));
}

function rawOut(command: string): string {
  return execSync(command, {
    encoding: 'utf-8',
    timeout: 120000,
    stdio: ['pipe', 'pipe', 'pipe'],
    maxBuffer: 16 * 1024 * 1024,
    env: { ...process.env, FORCE_COLOR: '0', NO_COLOR: '1' },
  });
}

function soql(q: string): any[] {
  const doc = shellJson(rawOut(`sf data query -q "${q.replace(/"/g, '\\"')}" --target-org Test-Org --json`));
  return (doc.result && doc.result.records) || [];
}

/** Idempotenter Fixture-Seed (Account + 2 Einsätze + Fall-Verknüpfung). */
function seedFixtures(): void {
  const file = path.join(__dirname, 'probes', 'SCRUM565_seed.apex');
  rawOut(`sf apex run --target-org Test-Org --file "${file}" --json`);
}

/** Report-Frame finden (Lightning rendert Reports im /reports/-iframe).
 *  Gemessen 25.12.: Frame-URL beginnt mit /reports/, Inhalt braucht bis ~20 s.
 *  NICHT ueber 'REPORT'-Text matchen — andere Frames enthalten ihn auch. */
async function reportFrame(page: Page): Promise<Frame> {
  for (let i = 0; i < 40; i++) {
    for (const f of page.frames()) {
      if (f === page.mainFrame()) continue;
      const t = await f.evaluate(() => document.body ? document.body.innerText : '').catch(() => '');
      if (t.includes('Total Records')) return f;
    }
    await page.waitForTimeout(1500);
  }
  throw new Error('Report-Frame mit "Total Records" nicht gefunden (Timeout 60 s).');
}

/** Total-Records-Zahl stabil lesen (zwei Lesen 4 s auseinander, SCRUM-529-Flake). */
async function stableTotal(frame: Frame): Promise<number> {
  const read = async (): Promise<number> => {
    const t = await frame.evaluate(() => document.body.innerText);
    const m = t.match(/Total Records\s*\n?\s*([\d.,]+)/);
    return m ? Number(m[1].replace(/\./g, '').replace(',', '.')) : -1;
  };
  const a = await read();
  await frame.page().waitForTimeout(4000);
  const b = await read();
  expect(a, 'Total Records erste Lesung').toBeGreaterThan(0);
  expect(b, 'Total Records stabil (zweite Lesung nach 4 s)').toBe(a);
  return a;
}

test.describe('[SCRUM-565] Einsatzplanung E2E', () => {
  test.setTimeout(240000);

  let fallId: string;
  let caseNumber: string;
  let einsatzGeplantId: string;

  test.beforeAll(() => {
    seedFixtures();
    const fälle = soql(
      `SELECT Id, CaseNumber FROM Case WHERE Account.Name = '${FIXTURE_KUNDE}' AND Subject = 'TEST-SCRUM565-E2E-Fall' LIMIT 1`
    );
    expect(fälle.length, 'Seed: Fixture-Fall vorhanden').toBe(1);
    fallId = fälle[0].Id;
    caseNumber = fälle[0].CaseNumber;
    const einsätze = soql(
      `SELECT Id FROM Einsatz__c WHERE Kunde__r.Name = '${FIXTURE_KUNDE}' AND Status__c = 'Geplant' ORDER BY CreatedDate LIMIT 1`
    );
    expect(einsätze.length, 'Seed: Geplant-Fixture vorhanden').toBe(1);
    einsatzGeplantId = einsätze[0].Id;
  });

  // ---- AC14: Im Fall sieht der Service-Mitarbeiter den nächsten Einsatz -----
  test('AC14: Fall-Page zeigt naechsten Einsatz (Datum + Techniker-Feld auf Layout)', async ({ page }) => {
    await page.goto(`/lightning/r/Case/${fallId}/view`, { waitUntil: 'domcontentloaded', timeout: 60000 });
    await page.locator('div.slds-global-header, one-appnav').first().waitFor({ state: 'visible', timeout: 60000 });

    // Related-List "Technikerbesuche (Fall)" — gemessen rendert sie ~12 s nach
    // Header; bis zu 30 s pollen statt Fix-Wait.
    await expect
      .poll(async () => (await page.evaluate(() => document.body.innerText)).includes('Technikerbesuche'), {
        timeout: 30000, message: 'Case-Page zeigt Related-List Technikerbesuche',
      })
      .toBe(true);

    // Details-Tab oeffnen (Rollup-Felder liegen dort; Probe3 25.12.: Feld +
    // Wert 28.12.2026 im Details-Body sichtbar).
    const details = page.getByRole('tab', { name: 'Details' });
    await details.first().waitFor({ state: 'visible', timeout: 30000 });
    await details.first().click();
    await page.waitForTimeout(4000);

    const body = await page.evaluate(() => document.body.innerText);
    expect(body, 'Details-Tab zeigt Naechster-Einsatz-Felder').toMatch(/Naechster Einsatz \(Datum\)/i);
    expect(body, 'Details-Tab zeigt Techniker-Rollup-Feld').toMatch(/Naechster Einsatz \(Techniker\)/i);
    // Datum locale-tolerant (Memory: Browser-Locale en-US vs. Org de).
    expect(body, 'Rollup-Datum = 28.12.2026 (locale-tolerant)').toMatch(
      /28\.12\.2026|12\/28\/2026|Dezember 28|28\. Dezember/
    );
  });

  // ---- AC7: Umbuchungsliste (Report Einsatz_Neuplanung) rendert -------------
  test('AC7: Report Einsatz_Neuplanung listet + sortiert Zur_Neuplanung-Einsaetze', async ({ page }) => {
    await page.goto(`/lightning/r/${REPORT_NEUPLANUNG}/view`, { waitUntil: 'domcontentloaded', timeout: 60000 });
    await page.locator('div.slds-global-header, one-appnav').first().waitFor({ state: 'visible', timeout: 60000 });
    const frame = await reportFrame(page);
    const total = await stableTotal(frame);
    // Ground truth: Zur_Neuplanung-Einsaetze in der Org.
    // (COUNT(Id) mit Alias — COUNT() ohne Alias liefert leere records, Memory.)
    const gt = soql(`SELECT COUNT(Id) total FROM Einsatz__c WHERE Status__c = 'Zur_Neuplanung'`);
    const orgCount = Number(gt[0]?.total ?? 0);
    expect(total, 'Report-Total = SOQL-Ground-Truth (Zur_Neuplanung)').toBe(orgCount);
    expect(orgCount, 'Ground truth mindestens 1 Fixture').toBeGreaterThanOrEqual(1);
    const text = await frame.evaluate(() => document.body.innerText);
    expect(text, 'Report-Beschreibung vorhanden').toMatch(/Umbuchungsliste/i);

    // Sortierung (AC 25093): "SLA-Endtermin aufsteigend, bei Gleichstand
    // Dringlich vor Normal" — reportiert ueber Neuplanung_Sortierung__c.
    // Ground truth per SOQL (gleicher Sortierschluessel), dann relative
    // Reihenfolge der Fixtures im Report-Text pruefen.
    const names = soql(
      `SELECT Name FROM Einsatz__c WHERE Kunde__r.Name = '${FIXTURE_KUNDE}' AND Status__c = 'Zur_Neuplanung' ORDER BY Neuplanung_Sortierung__c ASC`
    ).map((r: any) => r.Name as string);
    expect(names.length, 'Sortier-Fixtures vorhanden (>=3)').toBeGreaterThanOrEqual(3);
    const positions = names.map((n) => text.indexOf(n));
    positions.forEach((p, i) =>
      expect(p, `Fixture ${names[i]} im Report sichtbar`).toBeGreaterThanOrEqual(0));
    for (let i = 1; i < positions.length; i++) {
      expect(positions[i], `Report-Reihenfolge: ${names[i - 1]} (frueher) vor ${names[i]} (spaeter)`)
        .toBeGreaterThan(positions[i - 1]);
    }
  });

  // ---- AC16: Monatsübersicht (Report Einsatz_Monat) rendert ------------------
  test('AC16: Report Einsatz_Monat rendert Gruppen + Total Records', async ({ page }) => {
    await page.goto(`/lightning/r/${REPORT_MONAT}/view`, { waitUntil: 'domcontentloaded', timeout: 60000 });
    await page.locator('div.slds-global-header, one-appnav').first().waitFor({ state: 'visible', timeout: 60000 });
    const frame = await reportFrame(page);
    const total = await stableTotal(frame);
    expect(total, 'Monatsreport hat Records (>0)').toBeGreaterThan(0);
    const text = await frame.evaluate(() => document.body.innerText);
    expect(text, 'Monatsreport-Beschreibung (Service-Meeting)').toMatch(/Monatsreport|Service-Meeting/i);
    // Mindestens eine Gruppenspalte (Startzeitpunkt/Monat) sichtbar.
    expect(text, 'Monatsreport nach Monat gruppiert').toMatch(/Startzeitpunkt|Monat/i);
  });

  // ---- Record-Page-Felder (Basis für Disposition) ---------------------------
  test('Einsatz-Record-Page (Rich Page) zeigt Felder + Vorschlags-Karte', async ({ page }) => {
    await page.goto(`/lightning/r/Einsatz__c/${einsatzGeplantId}/view`, { waitUntil: 'domcontentloaded', timeout: 60000 });
    await page.locator('div.slds-global-header, one-appnav').first().waitFor({ state: 'visible', timeout: 60000 });
    // Rich Page + Aura-Karte brauchen Render-Zeit; bis zu 30 s pollen.
    await expect
      .poll(async () => (await page.evaluate(() => document.body.innerText)).includes('Techniker-Vorschlaege'), {
        timeout: 30000, message: 'Rich Page rendert die Vorschlags-Karte (PR #310)',
      })
      .toBe(true);
    await page.waitForTimeout(2000);
    const body = await page.evaluate(() => document.body.innerText);
    expect(body, 'Record-Page zeigt Status Feld').toMatch(/Status/);
    expect(body, 'Record-Page zeigt Wert Geplant').toMatch(/Geplant/);
    expect(body, 'Record-Page zeigt SLA-Endtermin').toMatch(/SLA-Endtermin/i);
  });

  // ---- Placement (PR #310): Tab "Meine Einsaetze" unter /lightning/n/ -------
  test('Tab Meine_Einsaetze rendert die Technikersicht-Karte', async ({ page }) => {
    await page.goto('/lightning/n/Meine_Einsaetze', { waitUntil: 'domcontentloaded', timeout: 60000 });
    await page.locator('div.slds-global-header, one-appnav').first().waitFor({ state: 'visible', timeout: 60000 });
    // Karten-Titel ist im Template unconditional — sein Erscheinen beweist,
    // dass c-meine-einsaetze gerendert wird (nicht Classic/Home).
    await expect
      .poll(async () => (await page.evaluate(() => document.body.innerText)).includes('Meine Technikerbesuche'), {
        timeout: 30000, message: 'Tab /lightning/n/Meine_Einsaetze rendert die Karte',
      })
      .toBe(true);
    const comp = await page.locator('c-meine-einsaetze').count();
    expect(comp, 'c-meine-einsaetze im DOM').toBeGreaterThan(0);
  });
});
