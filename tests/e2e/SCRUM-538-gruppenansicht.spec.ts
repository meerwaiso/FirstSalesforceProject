import { test, expect, type Locator, type Page } from '@playwright/test';
import { execSync } from 'node:child_process';
import { writeFileSync } from 'node:fs';
import { openRecordPage, openDetailsTab } from './record-page';

/**
 * [SCRUM-538] Gruppenweite Kundenansicht — Playwright E2E, Test-Org (Lightning).
 *
 * Acceptance criteria under test (ticket SCRUM-538, Kommentar 24736):
 *   AC1: "Jede Account zeigt alle sechs Gruppenzahlen; eine Tochtergesellschaft
 *        zeigt dieselben Werte wie der Mutterkonzern."
 *        -> UI-Seite: die Gruppenfelder auf dem Record-Layout渲染 mit denselben
 *           Werten auf Tochter- und Mutterseite; die Werte selbst werden als
 *           Source-of-truth per SOQL gegen die Org gelesen (Haus SCRUM-477/521).
 *   AC9: "Report: die 20 groessten Kundengruppen nach Umsatz der letzten 12
 *        Monate, mit Anzahl Firmen und offener Pipeline je Gruppe."
 *        -> Report Sales/Top20_Kundengruppen gerendert: genau 20 Zeilen,
 *           absteigend, Spalten inkl. Gruppengroesse + Gruppen-Pipeline,
 *           Zeilen = SOQL-Top-20 der Org (nicht hartcodiert).
 *
 * Session: frontdoor.jsp globalSetup (auth/storage-state.json), baseURL aus
 * org.ts (nie hartcodiert). Kein networkidle auf Lightning.
 *
 * Fixtures (TEST-538-E2E-*): self-seeded wenn abwesend, sonst uebersprungen
 * (Re-Runs bleiben schnell). Der async Rollup wird per Polling abgewartet,
 * bevor irgendetwas asserted wird. fuer AC9 wird zusaetzlich der
 * production-eigene Nightly-Batch (GroupRollupNightlyBatch) per anon Apex
 * ausgefuehrt — Rangbildung ist sein Job, ohne ihn haetten die frisch
 * geladenen Gruppen keinen Rang und tauchten nicht im Report auf.
 *
 * FLS-Negativproof (Service sieht kein Umsatz) ist NICHT hier: die Test-Org
 * hat 2/2 Lizenzen, beide System-Admin — ein zweiter UI-Session-User ist
 * plattformseitig nicht darstellbar. Der Negativproof laeuft als Apex
 * System.runAs() in SCRUM521_GroupFiguresFlsTest (Haus-Regel).
 */

const ORG = 'Test-Org';
const REPORT_DEVNAME = 'Top20_Kundengruppen'; // runtime-queried, nie hartcodiert

// --------------------------------------------------------------------------
// sf CLI helpers (house pattern: SCRUM-521 / SCRUM-365 specs)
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
function soqlCount(q: string): number {
  const d = jsonOf(shell(`sf data query --query ${JSON.stringify(q)} --target-org ${ORG} --json`));
  if (d.status !== 0) throw new Error(`SOQL-Fehler: ${JSON.stringify(d).slice(0, 300)}`);
  // Haus-Fakt: SELECT COUNT() liefert totalSize, records ist leer.
  return d.result.totalSize ?? d.result.records?.length ?? 0;
}
function sleep(ms: number): Promise<void> {
  return new Promise((resolve) => setTimeout(resolve, ms));
}

// --------------------------------------------------------------------------
// AC1-Fixture: dreistufige Gruppe mit Won-Umsatz, offener Pipeline und Cases
// --------------------------------------------------------------------------
const G_ROOT = 'TEST-538-E2E-Gamma-Holding';
const G_CHILD = 'TEST-538-E2E-Gamma-Subsidiary';
const G_GRAND = 'TEST-538-E2E-Gamma-Grandchild';
// Erwartete Gruppenfiguren (alle Mitglieder, gruppenweit):
const WIN_TOTAL = 3000000; // 1.5M root + 1M child + 0.5M grand
const PIPE_TOTAL = 200000; // 200K Prospecting auf dem Enkel
const CASES_TOTAL = 3; // 2 auf child + 1 auf root, alle offen

function accountIds(): Record<string, string> {
  const rows = soql(
    `SELECT Id, Name FROM Account WHERE Name IN ('${G_ROOT}', '${G_CHILD}', '${G_GRAND}')`
  );
  const m: Record<string, string> = {};
  for (const r of rows) m[r.Name] = r.Id;
  return m;
}

function seedFixturesViaApex(): void {
  const file = `${process.env.HOME}/.hermes/profiles/tester-agent/cache/scratch/scr538-seed.apex`;
  const names = [G_ROOT, G_CHILD, G_GRAND, ...RANK_GROUPS].map((n) => `'${n}'`).join(', ');
  const L: string[] = [];
  L.push(`List<Account> accs = new List<Account>();`);
  for (const n of [G_ROOT, G_CHILD, G_GRAND, ...RANK_GROUPS]) L.push(`accs.add(new Account(Name=${JSON.stringify(n).replace(/"/g, "'")}));`);
  L.push(`insert accs;`);
  // Hierarchie: root <- child <- grand (ParentId ist das Org-Feld, Haus-Befund 521).
  L.push(`Map<String, Id> byName = new Map<String, Id>();`);
  L.push(`for (Account a : [SELECT Id, Name FROM Account WHERE Name IN (${names})]) byName.put(a.Name, a.Id);`);
  L.push(`List<Account> rel = new List<Account>();`);
  L.push(`rel.add(new Account(Id=byName.get('${G_CHILD}'), ParentId=byName.get('${G_ROOT}')));`);
  L.push(`rel.add(new Account(Id=byName.get('${G_GRAND}'), ParentId=byName.get('${G_CHILD}')));`);
  L.push(`update rel;`);
  // Won-Deals (CloseDate im 12-Monats-Fenster), offene Pipeline, offene Cases.
  L.push(`List<Opportunity> opps = new List<Opportunity>();`);
  L.push(`opps.add(new Opportunity(Name='TEST-538-DEAL-R1', AccountId=byName.get('${G_ROOT}'), StageName='Closed Won', CloseDate=Date.newInstance(2026, 11, 15), Amount=1500000));`);
  L.push(`opps.add(new Opportunity(Name='TEST-538-DEAL-C1', AccountId=byName.get('${G_CHILD}'), StageName='Closed Won', CloseDate=Date.newInstance(2026, 11, 20), Amount=1000000));`);
  L.push(`opps.add(new Opportunity(Name='TEST-538-DEAL-G1', AccountId=byName.get('${G_GRAND}'), StageName='Closed Won', CloseDate=Date.newInstance(2026, 11, 25), Amount=500000));`);
  L.push(`opps.add(new Opportunity(Name='TEST-538-DEAL-OPEN', AccountId=byName.get('${G_GRAND}'), StageName='Prospecting', CloseDate=Date.newInstance(2027, 2, 15), Amount=200000));`);
  for (let i = 0; i < RANK_GROUPS.length; i++) {
    L.push(`opps.add(new Opportunity(Name='TEST-538-RANKDEAL-${i + 1}', AccountId=byName.get('${RANK_GROUPS[i]}'), StageName='Closed Won', CloseDate=Date.newInstance(2026, 11, 15), Amount=${rankAmount(i)}));`);
  }
  L.push(`insert opps;`);
  L.push(`List<Case> cases = new List<Case>();`);
  L.push(`cases.add(new Case(AccountId=byName.get('${G_CHILD}'), Subject='TEST-538-Case-C1', Status='New'));`);
  L.push(`cases.add(new Case(AccountId=byName.get('${G_CHILD}'), Subject='TEST-538-Case-C2', Status='New'));`);
  L.push(`cases.add(new Case(AccountId=byName.get('${G_ROOT}'), Subject='TEST-538-Case-R1', Status='New'));`);
  L.push(`insert cases;`);
  L.push(`System.debug('SCRUM538 E2E fixtures inserted');`);
  writeFileSync(file, L.join('\n'));
  const out = jsonOf(shell(`sf apex run --target-org ${ORG} --file ${file} --json`));
  if (out.status !== 0) throw new Error(`Seed-Anon fehlgeschlagen: ${JSON.stringify(out).slice(0, 400)}`);
}

type Figures = {
  won: number;
  pipeline: number;
  cases: number;
  size: number;
  level: number;
};

function readFigures(name: string): Figures | null {
  const rows = soql(
    `SELECT Group_Won_Revenue_12M__c, Group_Open_Pipeline__c, Group_Open_Cases__c, ` +
      `Group_Size__c, Group_Level__c FROM Account WHERE Name = '${name}'`
  );
  if (!rows.length) return null;
  const r = rows[0];
  return {
    won: Number(r.Group_Won_Revenue_12M__c ?? 0),
    pipeline: Number(r.Group_Open_Pipeline__c ?? 0),
    cases: Number(r.Group_Open_Cases__c ?? 0),
    size: Number(r.Group_Size__c ?? 0),
    level: Number(r.Group_Level__c ?? 0),
  };
}

/** Poll the async rollup until every member carries the expected group figures. */
async function waitForGroupFigures(): Promise<void> {
  const deadline = Date.now() + 180000;
  let last: any = null;
  while (Date.now() < deadline) {
    last = {
      root: readFigures(G_ROOT),
      child: readFigures(G_CHILD),
      grand: readFigures(G_GRAND),
    };
    const ok =
      last.root && last.child && last.grand &&
      last.root.size === 3 && last.child.size === 3 && last.grand.size === 3 &&
      last.root.won === WIN_TOTAL && last.child.won === WIN_TOTAL && last.grand.won === WIN_TOTAL &&
      last.root.cases === CASES_TOTAL && last.child.cases === CASES_TOTAL && last.grand.cases === CASES_TOTAL;
    if (ok) return;
    await sleep(5000);
  }
  throw new Error(`rollup did not land within 180s; last reading: ${JSON.stringify(last)}`);
}

// --------------------------------------------------------------------------
// Record-Page-Feldlesen (Haus-Muster SCRUM-365: slds-form-element per Label)
// --------------------------------------------------------------------------
async function fieldElement(page: Page, label: string): Promise<Locator> {
  const forms = page.locator('div.slds-form-element');
  const n = await forms.count();
  for (let i = 0; i < n; i++) {
    const t = await forms.nth(i).innerText().catch(() => '');
    if (t.includes(label)) return forms.nth(i);
  }
  throw new Error(`Kein slds-form-element mit Label „${label}" auf der Details-Seite`);
}

/** Angezeigter Feldwert als Zahl (deutsches Locale: "200.000,00 €" -> 200000). */
async function readNumericFieldValue(page: Page, label: string): Promise<number> {
  const el = await fieldElement(page, label);
  await el.locator('.test-id__field-value').first().waitFor({ state: 'attached', timeout: 15000 });
  const raw = (await el.locator('.test-id__field-value').first().innerText()).trim();
  const norm = raw
    .replace(/[\u00a0\u202f]/g, ' ')
    .replace(/[^\d.,-]/g, '');
  if (!norm || !/[\d]/.test(norm)) throw new Error(`Kein numerischer Wert in „${label}": „${raw}"`);
  let num: number;
  if (norm.includes('.') && norm.includes(',')) num = Number(norm.replace(/\./g, '').replace(',', '.'));
  else if (norm.includes(',')) num = Number(norm.replace(',', '.'));
  else num = Number(norm);
  if (!Number.isFinite(num)) throw new Error(`Wert „${raw}" fuer „${label}" nicht parsebar`);
  return num;
}

// --------------------------------------------------------------------------
// AC9-Fixture: 21 eigenstaendige Gruppen (je eine eigene Gruppe), Umsatz
// weit gespreizt (40M .. 2M), damit das Top-20-Limit scharf getestet wird.
// --------------------------------------------------------------------------
const RANK_PREFIX = 'TEST-538-E2E-Rank-';
const RANK_GROUPS = Array.from({ length: 21 }, (_, i) => `${RANK_PREFIX}${String(i + 1).padStart(2, '0')}`);
const rankAmount = (i: number): number => (21 - i) * 2000000; // 42M, 40M, ..., 2M

/** Fixtures nur anlegen wenn abwesend (Re-Runs bleiben schnell). */
function fixturesPresent(): boolean {
  return (
    soqlCount(`SELECT Id FROM Account WHERE Name = '${G_ROOT}'`) > 0 &&
    soqlCount(`SELECT Id FROM Account WHERE Name LIKE '${RANK_PREFIX}%'`) >= RANK_GROUPS.length
  );
}

/** Production-eigener Nightly (Rangbildung) per anon Apex — sein Job, nicht umgangen. */
function runNightlyBatch(): void {
  const file = `${process.env.HOME}/.hermes/profiles/tester-agent/cache/scratch/scr538-nightly.apex`;
  writeFileSync(
    file,
    `Database.executeBatch(new GroupRollupNightlyBatch());\nSystem.debug('SCRUM538 E2E: nightly executed');\n`
  );
  const t0 = new Date(Date.now() - 60000).toISOString(); // kleine Toleranz gegen Uhr-Drift
  const out = jsonOf(shell(`sf apex run --target-org ${ORG} --file ${file} --json`));
  if (out.status !== 0) throw new Error(`Nightly-Anon fehlgeschlagen: ${JSON.stringify(out).slice(0, 400)}`);
  // Async-Jab_abwarten: nur Jobs NACH t0 zaehlen, sonst liest man den
  // letzten (alten) Completed-Job und uebersieht den laufenden.
  const deadline = Date.now() + 240000;
  while (Date.now() < deadline) {
    const rows = soql(
      `SELECT Status, NumberOfErrors FROM AsyncApexJob ` +
        `WHERE ApexClass.Name = 'GroupRollupNightlyBatch' AND CreatedDate > ${t0} ` +
        `ORDER BY CreatedDate DESC LIMIT 1`
    );
    if (rows.length) {
      if (rows[0].Status === 'Completed') return;
      if (rows[0].Status === 'Failed') throw new Error(`Nightly-Batch failed: ${JSON.stringify(rows[0])}`);
    }
    sleep(5000);
  }
  throw new Error('Nightly-Batch lieferte kein Ergebnis innerhalb 240s');
}

/** German-locale amount ("2.500.000,00 €", "-" ) -> number (null when "-"). */
function parseAmount(s: string): number | null {
  const t = s.trim();
  if (!t || t === '-') return null;
  const norm = t.replace(/[\u00a0\u202f]/g, ' ').replace(/[^\d.,-]/g, '');
  if (!norm) return null;
  let num: number;
  if (norm.includes('.') && norm.includes(',')) num = Number(norm.replace(/\./g, '').replace(',', '.'));
  else if (norm.includes(',')) num = Number(norm.replace(',', '.'));
  else num = Number(norm);
  return Number.isFinite(num) ? num : null;
}

/** Guidance-Dialog ("Try the new … Setup") — der Titel ist NICHT fix
 *  (SCRUM-515-Befund: auch "Try the new Field Service Setup"), sein
 *  slds-backdrop_open blockiert jeden Klick auf der Record-Page
 *  (gemessen: Details-Tab-Click lief 5 min in den Backdrop). */
async function dismissGuidance(page: Page) {
  for (let attempt = 0; attempt < 3; attempt++) {
    const dlg = page.getByRole('dialog').filter({ hasText: /Try the new/i }).first();
    const dlgThere = (await dlg.count().catch(() => 0)) > 0;
    const backdrop = page.locator('div.slds-backdrop_open');
    const backdropThere = (await backdrop.count().catch(() => 0)) > 0;
    if (!dlgThere && !backdropThere) return;
    const dismiss = dlg.getByRole('button', { name: /dismiss|schlie/i }).first();
    if ((await dismiss.count().catch(() => 0)) > 0) {
      await dismiss.click({ timeout: 5000 }).catch(() => {});
    } else if (dlgThere) {
      await dlg.locator('button').first().click({ timeout: 5000 }).catch(() => {});
    }
    await page.waitForTimeout(800);
  }
}

/** Navigate + Details-Tab, Guidance-Dialog vor und nach dem Tab-Click zugekleckert. */
async function openRecordDetailsDismissed(page: Page, path: string) {
  await openRecordPage(page, path);
  await dismissGuidance(page);
  await openDetailsTab(page);
  await dismissGuidance(page); // der Dialog kann auch spaeter erscheinen
}

// --------------------------------------------------------------------------
// Specs
// --------------------------------------------------------------------------
test.describe('[SCRUM-538] Gruppenweite Kundenansicht', () => {
  test.setTimeout(300000);

  test.beforeAll(() => {
    if (!fixturesPresent()) seedFixturesViaApex();
  });

  test('AC1: jedes Gruppenmitglied traegt dieselben Gruppenzahlen — UI zeigt sie auf Tochter und Mutter', async ({ page }) => {
    // 1) Org-Seite (Source of Truth): alle drei Mitglieder, gruppenweit identisch.
    await waitForGroupFigures();
    const root = readFigures(G_ROOT)!;
    const child = readFigures(G_CHILD)!;
    const grand = readFigures(G_GRAND)!;
    for (const [name, f, level] of [[G_ROOT, root, 1], [G_CHILD, child, 2], [G_GRAND, grand, 3]] as const) {
      expect(f.won, `${name}: gruppenweiter Umsatz`).toBe(WIN_TOTAL);
      expect(f.pipeline, `${name}: gruppenweite Pipeline`).toBe(PIPE_TOTAL);
      expect(f.cases, `${name}: gruppenweite offenen Cases`).toBe(CASES_TOTAL);
      expect(f.size, `${name}: Gruppengroesse inkl. Top-Firma`).toBe(3);
      expect(f.level, `${name}: eigene Ebene unter dem Top-Konzern`).toBe(level);
    }

    // 2) UI-Seite: die Gruppenfelder auf dem Record-Layout, Tochter == Mutter.
    const ids = accountIds();
    expect(ids[G_CHILD], 'Fixture-Child fehlt in der Org').toBeTruthy();
    expect(ids[G_ROOT], 'Fixture-Root fehlt in der Org').toBeTruthy();

    await openRecordDetailsDismissed(page, `/lightning/r/${ids[G_CHILD]}/view`);
    await expectFieldText(page, 'Gruppengroesse', 3);
    await expectFieldText(page, 'Gruppenebene', 2);
    await expectFieldText(page, 'Offene Cases der Gruppe', CASES_TOTAL);
    await expectFieldNumeric(page, 'Gruppen-Pipeline offen (ganze Gruppe)', PIPE_TOTAL);

    await openRecordDetailsDismissed(page, `/lightning/r/${ids[G_ROOT]}/view`);
    await expectFieldText(page, 'Gruppengroesse', 3);
    await expectFieldText(page, 'Gruppenebene', 1);
    await expectFieldText(page, 'Offene Cases der Gruppe', CASES_TOTAL);
    await expectFieldNumeric(page, 'Gruppen-Pipeline offen (ganze Gruppe)', PIPE_TOTAL);
  });

  test('AC9: Top-20-Report zeigt genau 20 Groesste-Gruppen, absteigend, mit Groesse und Pipeline', async ({ page }) => {
    // Rangbildung ist Nacht-Arbeit: production-eigenen Nightly laufen lassen,
    // damit die frisch geseedeten Gruppen einen Rang erhalten.
    runNightlyBatch();

    // Source of Truth: SOQL-Top-20 (Rank-Tiebreak = Id-String, Haus-Befund
    // SCRUM538_NightlyCorrectionTest nightly_rankTie_idBreak).
    // NULLS LAST ist Pflicht: diese Org sortiert SOQL-DESC mit null an
    // ERSTER Stelle (gemessen: Edge Communications, Group_Won = null,
    // lag vor den 42M-Fixtures — der Report selbst filtert ueber das
    // Rang-Feld und ist davon nicht betroffen).
    const top = soql(
      `SELECT Name, Group_Won_Revenue_12M__c, Group_Size__c FROM Account ` +
        `WHERE ParentId = null ORDER BY Group_Won_Revenue_12M__c DESC NULLS LAST, Id ASC LIMIT 25`
    );
    const rankedRoots = soqlCount(`SELECT Id FROM Account WHERE ParentId = null AND Group_Revenue_Rank__c != null`);
    expect(rankedRoots, 'Org hat nicht mehr als 20 gerankte Wurzeln — Top-20-Limit waere then ungetestet').toBeGreaterThan(20);
    const expected = top.slice(0, 20).map((r) => r.Name);
    expect(expected[0], 'groesste geseedete Gruppe muss die Spitzenposition halten').toContain(RANK_PREFIX);

    // Report-Id zur Laufzeit auflosen (nie hartcodiert).
    const rep = soql(`SELECT Id FROM Report WHERE DeveloperName = '${REPORT_DEVNAME}'`);
    expect(rep.length, `Report ${REPORT_DEVNAME} existiert nicht in der Org`).toBe(1);
    const reportId = rep[0].Id;

    await page.goto(`/lightning/r/${reportId}/view`, { waitUntil: 'domcontentloaded', timeout: 60000 });
    await page.locator('div.slds-global-header, one-appnav').first().waitFor({ state: 'visible', timeout: 60000 });

    // Grid liegt in einem Frame, dessen url 'lightningReportApp' enthaelt
    // (Haus-Befund SCRUM-477/521: frameLocator("iframe") matcht hier nicht).
    let gridFrame: any = null;
    const gridDeadline = Date.now() + 120000;
    while (Date.now() < gridDeadline && !gridFrame) {
      for (const f of page.frames()) {
        if (f.url().includes('lightningReportApp')) { gridFrame = f; break; }
      }
      if (!gridFrame) await sleep(2000);
    }
    expect(gridFrame, 'kein lightningReportApp-Frame nach 120s').toBeTruthy();

    // Grid-Zeilen ueber den ARIA-Baum lesen: diese Report-Typ-Renderung
    // liefert rowheader/gridcell-Zeilen ("1 Account Name: X Gruppenumsatz …"),
    // die th/td-Selektoren der 521-Spec matchen hier nicht (gemessen am
    // Error-Context-Snapshot 2026-12-18).
    const dataRowTexts = async (): Promise<string[]> => {
      const snap = await gridFrame.locator('body').ariaSnapshot();
      const out: string[] = [];
      for (const line of snap.split('\n')) {
        const t = line.trim();
        // Nur die Zeilen-Nodes zaehlen (Snapshot-zeile beginnt mit
        // "- 'row \"1 Account Name: ..."); die Zellen-Nodes
        // (gridcell/generic/link) wiederholen denselben Text dreifach pro
        // Zeile (gemessen: 60 Treffer fuer 20 Zeilen).
        if (/^- '?row "\d+ Account Name:/.test(t)) out.push(t);
      }
      return out;
    };
    // Lazy grid + Total-Records-Zeile: zwei Lesen 4 s auseinander muessen
    // denselben Stand liefern (SCRUM-529-Flake: Mittelwert beim Rendern).
    let rows: string[] = [];
    let total: number | null = null;
    const rowsDeadline = Date.now() + 90000;
    while (Date.now() < rowsDeadline) {
      const a = await dataRowTexts();
      const mA = String(await gridFrame.locator('body').ariaSnapshot()).match(/Total Records (\d+)/);
      await sleep(4000);
      const b = await dataRowTexts();
      const mB = String(await gridFrame.locator('body').ariaSnapshot()).match(/Total Records (\d+)/);
      if (a.length === b.length && a.length > 0 && mA && mB && mA[1] === mB[1]) {
        rows = a;
        total = Number(mA[1]);
        break;
      }
    }
    expect(total, 'Report-Frame nennt keine stabile Total-Records-Zahl').not.toBeNull();
    // Caption-Zeile (Spalten) aus dem Snapshot: Labels + Sortierrichtung.
    const caption = String(await gridFrame.locator('body').ariaSnapshot())
      .split('\n')
      .filter((l: string) => l.includes('Column width'))
      .join(' ');
    expect(caption, `Spalten captions: ${caption.slice(0, 200)}`).toContain('Gruppengroesse');
    expect(caption, `Spalten captions: ${caption.slice(0, 200)}`).toMatch(/Pipeline/i);
    expect(caption, `Spalten captions: ${caption.slice(0, 200)}`).toMatch(/umsatz|revenue/i);
    expect(caption, `Sortierrichtung: ${caption.slice(0, 200)}`).toMatch(/largest-to-smallest|descending/i);

    // Die Org selbst sagt 20 (Total Records); das Render-Limit darf nicht
    // darueber liegen — sonst waere der Top-20-Nachweis unvollstaendig.
    expect(rows.length, `Grid rendert ${rows.length} von ${total} Zeilen`).toBe(total);
    expect(rows.length, 'Report muss genau 20 Datenzeilen zeigen (Top-20-Limit)').toBe(20);

    const names: string[] = [];
    const revenues: number[] = [];
    for (const t of rows) {
      const nameM = t.match(/Account Name: (.+?) Gruppenumsatz/);
      const revM = t.match(/Gruppenumsatz[^:]*: ([\d.,-]+|\s*-\s*)/);
      expect(nameM, `Zeile ohne Name: ${t.slice(0, 120)}`).not.toBeNull();
      names.push(nameM![1].trim());
      revenues.push(revM ? (parseAmount(revM[1]) ?? -1) : -1);
    }
    expect(names, 'Report-Reihenfolge weicht von der SOQL-Top-20-Reihenfolge ab').toEqual(expected);
    for (let i = 1; i < revenues.length; i++) {
      expect(revenues[i], `Zeile ${i + 1} ${names[i]} nicht absteigend nach Umsatz`).toBeLessThanOrEqual(revenues[i - 1]);
    }
    // Die 21.-platzierte Gruppe darf nicht mehr in den Zeilen stehen.
    const twentyFirst = top[20]?.Name;
    if (twentyFirst) {
      expect(names, 'Zeile 21 darf nicht im Top-20-Report stehen').not.toContain(twentyFirst);
    }
  });
});

// --------------------------------------------------------------------------
// Assert-Helfer fuer Record-Page-Feldwerte
// --------------------------------------------------------------------------
async function expectFieldText(page: Page, label: string, expected: number): Promise<void> {
  const el = await fieldElement(page, label);
  await el.locator('.test-id__field-value').first().waitFor({ state: 'attached', timeout: 15000 });
  const raw = (await el.locator('.test-id__field-value').first().innerText()).trim();
  const num = Number(raw.replace(/[^\d-]/g, ''));
  expect(num, `Feld „${label}" zeigt „${raw}", erwartet ${expected}`).toBe(expected);
}

async function expectFieldNumeric(page: Page, label: string, expected: number): Promise<void> {
  const val = await readNumericFieldValue(page, label);
  expect(val, `Feld „${label}" zeigt ${val}, erwartet ${expected}`).toBe(expected);
}