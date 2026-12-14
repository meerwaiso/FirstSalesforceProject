/**
 * SCRUM-529 — Account Data Quality Score: E2E-Verifikation in Test-Org.
 *
 * UI-Abdeckung hier:
 *  - AC2/AC4: Account-Seite (Score < 50) zeigt Score, Lücken-Liste und den
 *    Marker "UNVOELLLSTAENDIG" (Sektion "Datenqualität").
 *  - AC2 Gegenprobe: Account mit Score 100 zeigt den Score OHNE Marker.
 *  - AC7: Report "Kunden_Datenqualitaet" — "Total Records" trifft den
 *    SOQL-Zähler aller Accounts mit Score < 50 exakt (Architect-Pflicht (a):
 *    timeFrameFilter DUE_DATE/INTERVAL_CUSTOM koennte Saetze ausblenden).
 *
 * AC1/AC3/AC5/AC8: Apex (SCRUM529AccountDataQualityTest / ...FlsTest) —
 * eigene Laeufe, Ergebnisse in der Deckungstabelle im Jira-Kommentar.
 * AC6 (Backfill): als Vorbedingung per SOQL hier (0 Accounts ohne Score).
 *
 * Fixtures (Test-Org, gemessen 2026-12-14, docs/SCRUM-529-notizen.md):
 *  LOW  001WU0000242xNSYAY  Score 0, Luecken gefuellt, Marker UNVOELLLSTAENDIG
 *  FULL 001WU0000242xNHYAY  Score 100, kein Marker
 *
 * Locator-Quelle: Einmal-Probe 2026-12-14 (ariaSnapshot der Record-Page nach
 * Details-Tab-Klick; Report-Frame lightningReportApp). Die Org leitet Classic-
 * URLs auf Lightning um — es gibt keinen separaten Classic-Renderer; die
 * Lightning-Details rendern die Classic-Layout-Sektion (Haus 4b).
 */
import { test, expect, Page, Frame } from '@playwright/test';
import { execSync } from 'child_process';

const ORG = 'devops-agent@cline.test';
const REPORT_ID = '00OWU00000SDBGr2AP'; // Report "Kunden_Datenqualitaet" (Test-Org)
const ACCT_LOW = '001WU0000242xNSYAY';
const ACCT_FULL = '001WU0000242xNHYAY';

function sfJson(args: string): any {
  const raw = execSync(`FORCE_COLOR=0 NO_COLOR=1 sf ${args}`, {
    encoding: 'utf-8',
    stdio: ['pipe', 'pipe', 'pipe'],
  });
  return JSON.parse(raw.replace(/\x1b\[[0-9;]*[a-zA-Z]/g, ''));
}

/** SOQL-Zaehler via sf CLI (House-Muster tests/e2e/preflight.ts). */
function soqlCount(q: string): number {
  return sfJson(`data query -o ${ORG} -q ${JSON.stringify(q)} --json`).result.totalSize;
}

/** Ein Feld eines Accounts live aus der Org lesen (dynamische Erwartungen). */
function soqlField(q: string): any {
  const recs = sfJson(`data query -o ${ORG} -q ${JSON.stringify(q)} --json`).result.records;
  if (!recs || recs.length === 0) throw new Error(`SOQL lieferte 0 Zeilen: ${q}`);
  return recs[0];
}

/** Record-Page oeffnen, Shell abwarten, Details-Tab aktivieren (House 4b). */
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
 * House 4b2). Gibt den Snapshot zurueck, damit Folge-Assertions (z. B.
 * Marker-ABWESENHEIT) auf einem gerenderten Page-Stand laufen.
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

/** Report-Frame (lightningReportApp) abwarten (House 477/506). */
async function reportFrame(page: Page): Promise<Frame> {
  await page.goto(`/lightning/r/Report/${REPORT_ID}/view`, { waitUntil: 'domcontentloaded' });
  await page.locator('.slds-global-header').first()
    .waitFor({ state: 'visible', timeout: 60000 });
  const deadline = Date.now() + 120000;
  for (;;) {
    const frame = page.frames().find((fr) => fr.url().includes('lightningReportApp'));
    if (frame) return frame;
    if (Date.now() > deadline) throw new Error('Report-Frame (lightningReportApp) nicht aufgetaucht');
    await page.waitForTimeout(1000);
  }
}

test.describe('SCRUM-529 Account Data Quality', () => {
  // Lazy Report-Grid braucht mehr als die 30 s Default (House 477/506)
  test.setTimeout(240000);

  test.beforeAll(() => {
    // AC6-Vorbedingung: Backfill — kein Account darf ohne Score sein
    expect(
      soqlCount('SELECT Id FROM Account WHERE Data_Quality_Score__c = null'),
      'AC6: Accounts ohne Score muessen 0 sein'
    ).toBe(0);
  });

  test('AC2/AC4: Account unter 50 zeigt Score, Luecken-Liste und Marker', async ({ page }) => {
    // Erwartungen dynamisch aus der Org — keine hardcodierten Werte
    const acct = soqlField(
      `SELECT Data_Quality_Score__c, Data_Quality_Luecken__c, Data_Quality_Anzeige__c FROM Account WHERE Id = '${ACCT_LOW}'`
    );
    expect(acct.Data_Quality_Score__c, 'Fixture LOW muss Score < 50 haben').toBeLessThan(50);
    expect(acct.Data_Quality_Luecken__c, 'Fixture LOW muss eine Luecken-Liste haben').toBeTruthy();
    expect(acct.Data_Quality_Anzeige__c, 'Fixture LOW muss den Marker tragen').toBe('UNVOELLLSTAENDIG');

    await openRecordDetails(page, ACCT_LOW);
    // Gemonstert: heading "Datenqualität" [level=3], listitem mit
    // "Datenqualitaet unvollstaendig? UNVOELLLSTAENDIG", text "Data Quality
    // Score 0" und "Data Quality Luecken <Liste>"
    const snap = await snapshotUntil(page, /Datenqualit/);
    expect(snap).toContain('UNVOELLLSTAENDIG');
    expect(snap).toContain(`Data Quality Score ${acct.Data_Quality_Score__c}`);
    expect(snap).toContain(`Data Quality Lücken ${acct.Data_Quality_Luecken__c}`);
  });

  test('AC2 Gegenprobe: Account mit Score 100 zeigt Score ohne Marker', async ({ page }) => {
    const acct = soqlField(
      `SELECT Data_Quality_Score__c, Data_Quality_Anzeige__c FROM Account WHERE Id = '${ACCT_FULL}'`
    );
    expect(acct.Data_Quality_Score__c, 'Fixture FULL muss Score 100 haben').toBe(100);

    await openRecordDetails(page, ACCT_FULL);
    // positives Warten auf die Sektion = Live-Kontrolle; danach ist die
    // Marker-Abwesenheit belastbar (house 4e: Zero nur mit Kontrolle)
    const snap = await snapshotUntil(page, /Datenqualit/);
    expect(snap).toContain(`Data Quality Score ${acct.Data_Quality_Score__c}`);
    expect(snap).not.toContain('UNVOELLLSTAENDIG');
  });

  test('AC7: Report-Grand-Total trifft SOQL-Zaehler Score<50', async ({ page }) => {
    const soql = soqlCount('SELECT Id FROM Account WHERE Data_Quality_Score__c < 50');
    expect(soql, 'SOQL-Vorbedingung: Accounts mit Score<50 muessen existieren').toBeGreaterThan(0);

    const frame = await reportFrame(page);
    // "Total Records N" im Frame-Text pollen — ACHTUNG: die Total-Zeile
    // rendert voruebergehend einen Zwischenwert waehrend der Report-Ausfuehrung
    // (gemessen 2026-12-14: 318 beim ersten Match, Endwert 321 Sekunden spaeter
    // im Failure-Screenshot). Darum auf STABILITAET warten: zwei Lesen im
    // Abstand von 4 s muessen denselben Wert liefern, bevor asserted wird.
    const deadline = Date.now() + 120000;
    let text = '';
    let reported = -1;
    let stable = -1;
    for (;;) {
      text = await frame.evaluate(() => document.body.innerText);
      const m = text.match(/Total Records\s+(\d[\d.]*)/);
      if (m) {
        const v = parseInt(m[1].replace(/[^\d]/g, ''), 10);
        if (v === stable) { reported = v; break; }
        stable = v;
      }
      if (Date.now() > deadline) {
        throw new Error(`Report-Total bleibt instabil/ausbleibend (letzter Wert ${reported === -1 ? 'keiner' : stable}; SOQL sagt ${soql})`);
      }
      await page.waitForTimeout(4000);
    }
    // Architect-Pflicht (a): beide Zahlen im Fehlmeldungs-Kontext nennen
    expect(reported, `Report-Total muss dem SOQL-Zaehler (${soql}) exakt entsprechen`).toBe(soql);
    // Gruppierung pro Owner sichtbar (Caption-Zeile, House 477)
    expect(text).toContain('Account Owner');
    expect(text).toMatch(/Sorted by Account Owner/i);
  });
});