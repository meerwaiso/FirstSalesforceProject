import { test, expect, type Page } from '@playwright/test';
import { execSync } from 'child_process';
import path from 'path';
import { openRecordDetails } from './record-page';

/**
 * [SCRUM-516] Lead-Scoring — Playwright E2E, Test-Org (Lightning).
 *
 * Session: frontdoor.jsp globalSetup (auth/storage-state.json), baseURL from
 * playwright.config (org.ts). Network never networkidle on Lightning.
 *
 * Abgedeckte ACs hier (UI, Einzelsession als devops-agent):
 *   AC1  Score + Begruendung auf dem Lead-Details-Tab (Fixture-Record).
 *   AC6  ListView "Meine Leads nach Score": Scope=Mine (Header-Zaehler ==
 *        Org-Abfrage), Score-Spalten vorhanden, geschlossener Fixture nicht
 *        gelistet, Sortierung per Spalte-Klick (OP-3: Klick, nicht persistiert).
 *
 * Nicht hier (Begründung):
 *   AC2/AC3/AC4/AC5/AC7/AC8 — Apex-Nachweis (SCRUM516LeadScoreTest /
 *   SCRUM516LeadScoreFlsTest, runAs) + Org-Zählungen, siehe Jira-Coverage.
 *   AC8-UI: die E2E-Session ist System Administrator; das Admin-Profil hat
 *   plattformbedingt edit-Recht auf Custom Fields (gemessen:
 *   isUpdateable=true als Admin, 2026-12-08). Der Negativbeweis fuer
 *   Vertriebsuser ist der Apex-Test ac8_readPs_scoreReadableButNotEditable.
 *
 * Locators PROBED gegen diese Org am 2026-12-08 (scratch/probe516*.js):
 *   - ListView rendert unter /lightning/o/Lead/list?filterName=<ApiName>.
 *   - Header-Zaehler-Text: "Select N items" im body.
 *   - Spalten: th[aria-label="Lead Score"], th[aria-label="Lead Score Begruendung"].
 *   - Sort-Klick: das th selbst hat Hoehe 0 (Label im Shadow-Root); der Klick
 *     geht auf das innere <lightning-primitive-header-factory> (Box 74x32),
 *     danach aria-sort="ascending"/"descending" am th.
 *   - Details-Tab: Labels "Lead Score" / "Lead Score Begruendung" (ohne
 *     Umlaut — so im Feld-Meta), Wert und Reason-Text als body.innerText.
 *
 * Fixtures (TEST-SCRUM-516-*, Seed via tests/e2e/scr516-seed.apex, Cleanup
 * in afterAll — Leak pro Run vermeiden):
 *   SCORE  offen, Technology/Web/50MA  -> Config (10+15+20) = 45, hoechster
 *          Score im Besitz des Test-Users -> bei absteigender Sortierung Zeile 1.
 *   CLOSED Closed - Not Converted      -> kein Score (AC4), nicht in der Liste.
 */

const FIXTURE_SCORE = 'TEST-SCRUM-516-SCORE';
const FIXTURE_CLOSED = 'TEST-SCRUM-516-CLOSED';
const ORG = 'Test-Org';

/** SOQL mit Warnungs-Scherbung (sf schreibt Update-Warning vor das JSON). */
function soql(query: string): any {
  const out = execSync(
    `sf data query --query "${query.replace(/"/g, '\\"')}" --target-org ${ORG} --json 2>/dev/null || true`,
    { env: { ...process.env, FORCE_COLOR: '0' }, encoding: 'utf-8' },
  );
  return JSON.parse(out.slice(out.indexOf('{'))).result;
}

function apexFile(rel: string): void {
  execSync(`sf apex run -f ${rel} --target-org ${ORG}`, {
    env: { ...process.env, FORCE_COLOR: '0' },
    encoding: 'utf-8',
    timeout: 240000,
  });
}

/** Lead-ID einer Fixture-Company (falsifizierbar: muss genau 1 sein). */
function fixtureId(company: string): string {
  const recs = soql(`SELECT Id FROM Lead WHERE Company='${company}'`).records;
  expect(recs.length, `Fixture ${company} fehlt in der Org — Seed defekt`).toBe(1);
  return recs[0].Id;
}

test.describe('[SCRUM-516] Lead-Scoring (UI)', () => {
  test.describe.configure({ timeout: 240000 });

  let scoreLeadId: string;
  let closedLeadId: string;
  let openMineCount: number;

  test.beforeAll(() => {
    // Seed ist idempotent (SEED_SKIP, wenn Fixtures existieren).
    apexFile(path.resolve('tests/e2e/scr516-seed.apex'));
    scoreLeadId = fixtureId(FIXTURE_SCORE);
    closedLeadId = fixtureId(FIXTURE_CLOSED);
    // Eigene User-ID dynamisch (nie aus der Erinnerung — Hausregel).
    const myUserId = soql(`SELECT Id FROM User WHERE Username='devops-agent@cline.test'`).records[0].Id;
    // AC6-Referenzzaehlung: eigene, offene Leads (Status-basiert — NICHT
    // IsConverted, das zaehlt Closed-Status-Leads mit; Befund Tester 2026-12-08).
    openMineCount = soql(
      `SELECT COUNT() FROM Lead WHERE Status IN ('Open - Not Contacted','Working - Contacted') ` +
      `AND OwnerId='${myUserId}'`,
    ).totalSize;
    // AC4/AC5 live mitlesen (Beleg fuer den Testbericht, kein UI-Test).
    const openTotal = soql(
      `SELECT COUNT() FROM Lead WHERE Status IN ('Open - Not Contacted','Working - Contacted')`,
    ).totalSize;
    const openScored = soql(
      `SELECT COUNT() FROM Lead WHERE Status IN ('Open - Not Contacted','Working - Contacted') ` +
      `AND Lead_Score__c != null`,
    ).totalSize;
    const closedScored = soql(
      `SELECT COUNT() FROM Lead WHERE Status NOT IN ('Open - Not Contacted','Working - Contacted') ` +
      `AND Lead_Score__c != null`,
    ).totalSize;
    console.log(`[AC5] offene Leads: ${openTotal} | davon mit Score: ${openScored} | eigene offene: ${openMineCount} | geschlossene mit Score (erwartet 0): ${closedScored}`);
    expect(closedScored, 'AC4-Querschnitt: geschlossene Leads duerfen keinen Score tragen').toBe(0);
    expect(openScored, 'AC5: jeder offene Lead hat einen Score').toBe(openTotal);
  });

  test.afterAll(() => {
    // Cleanup: Fixture-Leads (inkl. ihrer Tasks) wieder loeschen.
    try { apexFile(path.resolve('tests/e2e/scr516-cleanup.apex')); } catch { /* best effort */ }
    const left = soql(`SELECT COUNT() FROM Lead WHERE Company LIKE 'TEST-SCRUM-516-%'`).totalSize;
    console.log(`[CLEANUP] verbleibende TEST-SCRUM-516-Leads: ${left}`);
  });

  test('AC1: offener Lead zeigt Score 0-100 und Begruendung auf dem Details-Tab', async ({ page }) => {
    await openRecordDetails(page, `/lightning/r/Lead/${scoreLeadId}/view`);
    const body = await page.evaluate(() => document.body.innerText);
    // Label + Wert + Reason-Text wie geprobt: "Lead Score\n45\n...\nSumme: 45"
    expect(body, 'Label "Lead Score" fehlt auf dem Details-Tab').toContain('Lead Score');
    expect(body, 'Score-Wert 45 fehlt (Config: 10+15+20)').toMatch(/Lead Score\s*\n\s*45\b/);
    expect(body, 'Begruendung fehlt (Label "Lead Score Begruendung", ohne Umlaut)').toContain('Lead Score Begruendung');
    expect(body, 'Begruendung nennt die Summe 45').toContain('Summe: 45');
    // AC1-Grenze: Score zwischen 0 und 100
    const m = body.match(/Lead Score\s*\n\s*(\d+)/);
    expect(m, 'Score-Zahl nicht lesbar').toBeTruthy();
    const score = Number(m![1]);
    expect(score).toBeGreaterThanOrEqual(0);
    expect(score).toBeLessThanOrEqual(100);
  });

  test('AC6a: ListView zeigt nur eigene offene Leads, Score-Spalten vorhanden', async ({ page }) => {
    await page.goto('/lightning/o/Lead/list?filterName=Meine_Leads_Nach_Score', { waitUntil: 'domcontentloaded', timeout: 60000 });
    await page.locator('div.slds-global-header, one-appnav').first().waitFor({ state: 'visible', timeout: 60000 });
    await page.waitForTimeout(6000);

    // Header-Zaehler == Org-Zaehlung (Scope Mine, nur offene Leads).
    // List Views rendern max. ~14 Zeilen — der Zaehler ist die belastbare Groesse.
    const body = await page.evaluate(() => document.body.innerText);
    const stated = Number(body.match(/Select (\d+) items?/i)?.[1] ?? '0');
    expect(stated, 'Header-Zaehler nicht lesbar — Liste gerendert?').toBeGreaterThan(0);
    expect(stated, 'AC6: Listengroesse != eigene offene Leads (Scope lekkt oder filtert zu viel)').toBe(openMineCount);

    // Spalten der ListView-Metadaten sind gerendert.
    const heads = await page.$$eval('th[aria-label]', els => els.map(e => e.getAttribute('aria-label')));
    expect(heads, 'Spalte "Lead Score" fehlt in der ListView').toContain('Lead Score');
    expect(heads, 'Spalte "Lead Score Begruendung" fehlt in der ListView').toContain('Lead Score Begruendung');

    // Geschlossener Fixture (AC4) darf nicht gelistet sein.
    expect(body, `${FIXTURE_CLOSED} ist geschlossen und darf nicht in der offenen Liste stehen`).not.toContain(FIXTURE_CLOSED);
  });

  test('AC6b: Sortierung per Score-Spalten-Klick, hoechster Score (Fixture 45) zuerst', async ({ page }) => {
    await page.goto('/lightning/o/Lead/list?filterName=Meine_Leads_Nach_Score', { waitUntil: 'domcontentloaded', timeout: 60000 });
    await page.locator('div.slds-global-header, one-appnav').first().waitFor({ state: 'visible', timeout: 60000 });
    await page.waitForTimeout(6000);

    // Der Klick geht auf das innere Header-Factory-Element (th hat Hoehe 0,
    // Label im Shadow-Root) — so gemessen 2026-12-08.
    const scoreHeader = page.locator('th[aria-label="Lead Score"] lightning-primitive-header-factory').first();
    const sortOf = async (): Promise<string | null> =>
      page.locator('th[aria-label="Lead Score"]').first().getAttribute('aria-sort');

    // OP-3: Sortierung per Klick; Richtung unbekannts Startzustands — Klick
    // bis descending (max. 2), dann UNBEDINGT pruefen.
    for (let i = 0; i < 2; i++) {
      if ((await sortOf()) === 'descending') break;
      await scoreHeader.click({ force: true, timeout: 15000 });
      await page.waitForTimeout(5000);
    }
    expect(await sortOf(), 'Klick auf Score-Spalte erzeugt keinen descending-Sort').toBe('descending');

    // Erste Datenzeile = hoechster Score = Fixture (45 ist Maximum im Besitz
    // des Test-Users, org-seitig gemessen 2026-12-08: top = [45, 20, 0, ...]).
    const snap = await page.ariaSnapshot();
    const rows = snap.split('\n').filter((l) => /row "Select Item/.test(l));
    expect(rows.length, 'keine Datenzeilen nach Sortierung').toBeGreaterThan(0);
    expect(rows[0], 'erste Zeile nach Score-Abstieg ist nicht der Fixture-Lead').toContain(FIXTURE_SCORE);
    expect(rows[0], 'erste Zeile zeigt Score 45').toContain('45');
    expect(rows[0], 'erste Zeile zeigt die Begruendung mit Summe 45').toContain('Summe: 45');
  });
});