import { test, expect } from '@playwright/test';
import { execSync } from 'node:child_process';

/**
 * [SCRUM-571] Kunden-Bestellnummer — Playwright E2E, Test-Org.
 *
 * AC5 (Report-Ebene; offener Prüfpunkt aus Architect-Kommentar 25175):
 *   Report "Chancen_Bestellnummer_Fehlt" muss die offene Flag-Chance OHNE
 *   Nummer listen. Gemessen 30.12.2026 in Test-Org:
 *   - Der Leer-Wert-Filter (equals + leer) FUNKTIONIERT: Chance mit Nummer
 *     und Nicht-Flag-Chance werden korrekt ausgeschlossen, Chance ohne
 *     Nummer wird gefunden (Total 1, wenn CloseDate im Runner-Fenster).
 *   - DEFECT: Der Lightning-Runner-Default "Close Date: Current FQ
 *     (01.10.2026 - 31.12.2026)" blendet Chancen mit CloseDate ausserhalb
 *     des aktuellen Fiscal Quarters STUMM aus (Total 0 bei +30 Tagen,
 *     Total 1 bei heute — Falsifikation per Date-Revert messbar).
 *   Dieser Test ist therefore ROT, bis der Datums-Scope gefixt ist
 *   (Bug-Ticket, verlinkt auf SCRUM-571).
 *
 * AC2/OS-1 (Sichtbarkeit ohne Kunden oeffnen):
 *   Die Lightning-Record-Seiten rendern die Felder (aus dem Classic-Layout
 *   der Repo-Deltas) — per DOM-Probe verifiziert 30.12.2026:
 *   Chance: listitem "Bestellnummer (Kunde) Bestellnummer ZWINGEND - fehlt"
 *   + Button "Edit Bestellnummer des Kunden";
 *   Kunde: Button "Edit Bestellnummer zwingend".
 *   Ein separates Classic-UI existiert in dieser Org NICHT erreichbar
 *   (Instanz-URL leitet auf /lightning/r/... zurueck) — dokumentiert,
 *   nicht als Defect gewertet.
 *
 * Session: frontdoor.jsp globalSetup (auth/storage-state.json), baseURL aus
 * org.ts (nie hartcodiert). Kein networkidle auf Lightning. Fixtures:
 * tests/e2e/scr571-e2e-seed.apex (idempotent: delete-first, in beforeAll).
 */

const ORG = 'Test-Org';
const REPORT_DEVNAME = 'Chancen_Bestellnummer_Fehlt';
const FIX_OPP_A = 'TEST-571-E2E-A ohneNummer';
const FIX_OPP_B = 'TEST-571-E2E-B mitNummer';
const FIX_OPP_C = 'TEST-571-E2E-C keinFlag';
const FIX_ACC_FLAG = 'TEST-571-E2E-FLAG';

// --------------------------------------------------------------------------
// sf-CLI-Helfer (Haus-Pattern SCRUM-562/538)
// --------------------------------------------------------------------------
function shell(command: string): string {
  return execSync(command, {
    encoding: 'utf-8',
    timeout: 300000,
    stdio: ['pipe', 'pipe', 'pipe'],
    env: { ...process.env, FORCE_COLOR: '0', NO_COLOR: '1' },
  });
}
function jsonOf(out: string): any {
  const clean = out
    .replace(/\uFEFF/g, '')
    .replace(/\u001b\[[0-9;]*[a-z]/gi, '');
  const start = clean.indexOf('{');
  const end = clean.lastIndexOf('}');
  if (start < 0 || end < start) throw new Error(`Kein JSON in sf-Antwort: ${out.slice(0, 300)}`);
  return JSON.parse(clean.slice(start, end + 1));
}
function soql(q: string): any[] {
  const d = jsonOf(shell(`sf data query --query ${JSON.stringify(q)} --target-org ${ORG} --json`));
  if (d.status !== 0) throw new Error(`SOQL-Fehler: ${JSON.stringify(d).slice(0, 300)} — Query: ${q}`);
  return d.result.records;
}
function sleep(ms: number): Promise<void> {
  return new Promise((resolve) => setTimeout(resolve, ms));
}

test.describe('SCRUM-571 Bestellnummer (AC5-Report + AC2/OS-1 Sichtbarkeit)', () => {
  test.setTimeout(300000);

  test.beforeAll(() => {
    // Idempotenter Seed (delete-first): Fixtures sind auch Repro-Zustand
    // fuer das Bug-Ticket (CloseDate +30 Tage = ausserhalb Current FQ).
    shell(`sf apex run --file tests/e2e/scr571-e2e-seed.apex --target-org ${ORG}`);
  });

  test('AC5: offene Flag-Chance ohne Nummer steht im Report (Default-Ansicht)', async ({ page }) => {
    // Source of Truth: die Report-Prädikate per SOQL (Haus 562).
    const soll = soql(
      `SELECT Id FROM Opportunity WHERE Account.Bestellnummer_Pflicht__c = true ` +
      `AND IsClosed = false AND Bestellnummer_Kunde__c = null`
    );
    expect(soll.length, 'SOQL-Prädikat findet genau Fixture A').toBe(1);

    // Report-Id zur Laufzeit aufloesen (Haus 538: nie hartcodiert).
    const rep = soql(`SELECT Id FROM Report WHERE DeveloperName = '${REPORT_DEVNAME}'`);
    expect(rep.length, `Report ${REPORT_DEVNAME} existiert nicht in der Org`).toBe(1);

    await page.goto(`/lightning/r/${rep[0].Id}/view`, { waitUntil: 'domcontentloaded', timeout: 60000 });
    await page.locator('div.slds-global-header, one-appnav').first()
      .waitFor({ state: 'visible', timeout: 60000 });

    // Grid-Frame (Haus 477/538: frames() pollen, frameLocator matcht nicht).
    let grid: any = null;
    const gridDeadline = Date.now() + 120000;
    while (Date.now() < gridDeadline && !grid) {
      for (const f of page.frames()) {
        if (f.url().includes('lightningReportApp')) { grid = f; break; }
      }
      if (!grid) await sleep(2000);
    }
    expect(grid, 'kein lightningReportApp-Frame nach 120s').toBeTruthy();

    // Stabilitaet: zwei Lesen 4 s auseinander (SCRUM-529-Flake).
    let total: number | null = null;
    let snapText = '';
    const rowsDeadline = Date.now() + 90000;
    while (Date.now() < rowsDeadline) {
      const a = String(await grid.locator('body').ariaSnapshot());
      const ma = a.match(/Total Records (\d+)/);
      await sleep(4000);
      const b = String(await grid.locator('body').ariaSnapshot());
      const mb = b.match(/Total Records (\d+)/);
      if (ma && mb && ma[1] === mb[1]) {
        total = Number(ma[1]);
        snapText = a;
        break;
      }
    }
    expect(total, 'Report-Frame nennt keine stabile Total-Records-Zahl').not.toBeNull();

    // DEFECT-NACHWEIS (Bug-Ticket): Runner-Default "Current FQ" verbirgt
    // die Chance mit CloseDate ausserhalb des Fensters -> Total 0 != 1.
    expect(
      total,
      `Report zeigt ${total} Zeile(n), SOQL-Praedikat sagt ${soll.length} — ` +
      `Default-Datumscope (Current FQ) verbirgt offene Chancen mit ` +
      `CloseDate ausserhalb des Current Fiscal Quarters`
    ).toBe(soll.length);

    expect(snapText, `Fixture A (${FIX_OPP_A}) fehlt im Report`).toContain(FIX_OPP_A);
    expect(snapText, 'Chance MIT Nummer darf nicht im Report stehen (Leer-Filter)').not.toContain(FIX_OPP_B);
    expect(snapText, 'Nicht-Flag-Chance darf nicht im Report stehen (Flag-Filter)').not.toContain(FIX_OPP_C);
  });

  test('AC2/OS-1: Sichtfeld auf der Chance + Flag am Kunden (Lightning, Details-Tab)', async ({ page }) => {
    const [opp] = soql(`SELECT Id, Name FROM Opportunity WHERE Name = '${FIX_OPP_A}'`);
    expect(opp, 'Fixture A fehlt — Seed gelaufen?').toBeTruthy();
    await page.goto(`/lightning/r/${opp.Id}/view`, { waitUntil: 'domcontentloaded', timeout: 60000 });
    await page.locator('div.slds-global-header, one-appnav').first()
      .waitFor({ state: 'visible', timeout: 60000 });
    await page.getByRole('tab', { name: 'Details' }).click({ timeout: 20000 });
    await sleep(3000);

    // Probe-verifiziert 30.12.2026 (npm run probe / DOM-AriaSnapshot):
    await expect(
      page.getByText('Bestellnummer ZWINGEND - fehlt').first()
    ).toBeVisible({ timeout: 20000 });
    await expect(
      page.getByRole('button', { name: 'Edit Bestellnummer des Kunden' })
    ).toBeVisible({ timeout: 10000 });

    const [acc] = soql(`SELECT Id FROM Account WHERE Name = '${FIX_ACC_FLAG}'`);
    expect(acc, 'Fixture-Account fehlt').toBeTruthy();
    await page.goto(`/lightning/r/${acc.Id}/view`, { waitUntil: 'domcontentloaded', timeout: 60000 });
    await sleep(3000);
    await page.getByRole('tab', { name: 'Details' }).click({ timeout: 20000 });
    await sleep(3000);
    await expect(
      page.getByRole('button', { name: 'Edit Bestellnummer zwingend' })
    ).toBeVisible({ timeout: 20000 });
  });
});