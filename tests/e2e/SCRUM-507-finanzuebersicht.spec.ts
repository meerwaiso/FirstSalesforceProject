import { test, expect, Page } from "@playwright/test";
import { resolveOrg } from "./org";
import { requireData } from "./preflight";
import { execSync } from "child_process";

/**
 * SCRUM-507 UI-Abnahme — AC11 (Finanz-Ansicht; PO-Auflage Kommentar 24330:
 * Playwright gegen DIE ANSICHT) und AC1 (Abrechnung erreichbar, zeigt ihre Daten).
 *
 * Verifizierte URLs (Probe v2, 2026-12-06, Test-Org):
 *   Finanz-Tab: /lightning/n/Commission_Finance_Overview
 *     — NICHT /lightning/t/... : das leitet auf die Startseite um (gemessen).
 *   Record:     /lightning/r/Commission_Statement__c/<Id>/view
 *
 * NICHT abgedeckt hier: die Buttons „Freigeben“/„Neu berechnen“ (AC8/AC9-UI).
 * Die Record Page Commission_Statement_RecordPage ist deployt, aber nicht als
 * Org-Default aktiv (Haus-Fakt 460, SCRUM-504-Präzedenz 24294(2): Aktivierung
 * = Setup-UI-Schritt, User-Aktion). Freigabe-Semantik ist Apex-belegt
 * (ac9_*, approvalController_*, Lauf 707WU00001YkMbS, 49/49).
 *
 * Seed: tests/e2e/scr507-seed.apex (echte Engine, deterministische Zahlen:
 * Ziel 100.000 Q4/2026, 5 %/8 %, Nov-Deal 10.000 -> 500, Dez-Deal 20.000 -> 1.000).
 */

function sfQuery(sql: string): any[] {
  const raw = execSync(
    `sf data query --target-org Test-Org -q "${sql}" --json`,
    {
      encoding: "utf-8",
      stdio: ["pipe", "pipe", "pipe"]
    }
  );
  return JSON.parse(raw.replace(/\x1b\[[0-9;]*[a-zA-Z]/g, "")).result.records;
}

/** COUNT()-Queries legen their Zahl in result.totalSize, records ist leer (Haus-Bekanntheit). */
function sfCount(sql: string): number {
  const raw = execSync(
    `sf data query --target-org Test-Org -q "${sql}" --json`,
    {
      encoding: "utf-8",
      stdio: ["pipe", "pipe", "pipe"]
    }
  );
  return JSON.parse(raw.replace(/\x1b\[[0-9;]*[a-zA-Z]/g, "")).result.totalSize;
}

/** In-app Guidance-Dialog (Haus-Pattern SCRUM-381) stiehlt Eingaben — zugekle. */
async function dismissGuidance(page: Page) {
  const dlg = page.getByRole("dialog", {
    name: /Try the new Salesforce Setup/i
  });
  if (await dlg.count()) {
    await dlg
      .getByRole("button")
      .first()
      .click({ timeout: 5000 })
      .catch(() => {});
    await page.waitForTimeout(500);
  }
}

async function shellUp(page: Page) {
  try {
    await page.waitForSelector(".slds-global-header", {
      state: "visible",
      timeout: 40000
    });
  } catch {}
  await page.waitForTimeout(6000);
  await dismissGuidance(page);
}

interface Stmt {
  Id: string;
  Name: string;
  Team_Name__c: string | null;
  Total_Commission__c: number;
}

test.describe("[SCRUM-507] Provisions-UI (AC11/AC1)", () => {
  test.describe.configure({ timeout: 240000 });

  let nov: Stmt;
  let dec: Stmt;
  let team: string;

  test.beforeAll(() => {
    // Seed über die echte Engine (idempotent: Sweep + Aufbau + Selbstprüfung 500/1000)
    execSync(
      "sf apex run --file tests/e2e/scr507-seed.apex --target-org Test-Org --json",
      {
        encoding: "utf-8",
        timeout: 300000,
        stdio: ["pipe", "pipe", "pipe"]
      }
    );
    const rows = sfQuery(
      "SELECT Id, Name, Team_Name__c, Total_Commission__c FROM Commission_Statement__c " +
        "WHERE Rep_Period_Key__c != null AND Period_Month__c IN (2026-11-01, 2026-12-01) " +
        "ORDER BY Period_Month__c"
    ) as Stmt[];
    // Genau eine Abrechnung je Rep und Monat (AC1-Kern) — hier: eine je Fixture-Monat
    expect(
      rows.length,
      "AC1: genau zwei Fixture-Abrechnungen (Nov + Dez)"
    ).toBe(2);
    nov = rows[0];
    dec = rows[1];
    expect(nov.Total_Commission__c).toBe(500);
    expect(dec.Total_Commission__c).toBe(1000);
    team = nov.Team_Name__c || "Ohne Team";
    requireData([
      {
        ac: "AC11",
        what: "November-Abrechnung mit Total 500 geseedet",
        soql: "SELECT Id FROM Commission_Statement__c WHERE Total_Commission__c = 500 AND Period_Month__c = 2026-11-01"
      },
      {
        ac: "AC11",
        what: "Dezember-Abrechnung mit Total 1000 geseedet",
        soql: "SELECT Id FROM Commission_Statement__c WHERE Total_Commission__c = 1000 AND Period_Month__c = 2026-12-01"
      }
    ]);
  });

  test.afterAll(() => {
    try {
      execSync(
        "sf apex run --file tests/e2e/scr507-cleanup.apex --target-org Test-Org --json",
        {
          encoding: "utf-8",
          timeout: 300000,
          stdio: ["pipe", "pipe", "pipe"]
        }
      );
    } catch (e) {
      console.log("CLEANUP_WARNING: " + String(e).slice(0, 300));
    }
    // Haus 497: nach dem Lauf nachmessen, nicht nur löschen behaupten
    try {
      const st = sfCount("SELECT COUNT() FROM Commission_Statement__c");
      const dl = sfCount(
        "SELECT COUNT() FROM Opportunity WHERE Name LIKE 'TEST-SCRUM507-E2E%'"
      );
      console.log(
        `POST_RUN_COUNT statements_total=${st} fixture_deals_remaining=${dl}`
      );
    } catch {}
  });

  test("AC11: Finanz-Ansicht zeigt 12-Monats-Serie mit Totalen und Delta zum Vormonat", async ({
    page
  }) => {
    await page.goto("/lightning/n/Commission_Finance_Overview", {
      waitUntil: "domcontentloaded",
      timeout: 90000
    });
    await shellUp(page);

    // Die Karte der LWC — nur sichtbar wenn das Feature tatsächlich rendert
    await expect(page.getByText("Provision je Team und Monat")).toBeVisible({
      timeout: 30000
    });

    const table = page.locator("table").first();
    await expect(table).toBeVisible({ timeout: 15000 });
    console.log(
      "TABLE_DUMP>>>" + (await table.innerText()).replace(/\n/g, " | ") + "<<<"
    );

    // Kopfzeile: Team + genau 12 Monatspalten (Jan 26 … Dez 26)
    const headers = (await page.locator("thead th").allInnerTexts()).map((h) =>
      h.trim()
    );
    expect(headers.length, "AC11: Team + 12 Monatspalten").toBe(13);
    expect(headers[0]).toBe("Team");
    expect(headers[1]).toBe("Jan 26");
    expect(headers[12]).toBe("Dez 26");

    // Team-Zeile des geseedeten Reps
    const row = page.locator("tbody tr").filter({ hasText: team }).first();
    await expect(row).toBeVisible({ timeout: 15000 });
    const cells = (await row.locator("td").allInnerTexts()).map((c) =>
      c.trim()
    );
    expect(cells.length, "AC11: eine Zelle je Monat").toBe(12);

    // Jan = erster Monat der Serie: Total 0,00, Delta „—" (keine Vorgängermonth)
    expect(cells[0]).toContain("—");
    // Nov (Index 10): Total 500,00 — Engine-Zahl aus dem Seed
    expect(cells[10]).toMatch(/500[,.]00/);
    // Dez (Index 11): Total 1.000,00 und Delta (+500,00) zum Vormonat
    expect(cells[11]).toMatch(/000[,.]00/);
    expect(cells[11]).toMatch(/\(\+500[,.]00\)/);
  });

  test("AC1: Abrechnungs-Record ist erreichbar und zeigt seine Stammdaten", async ({
    page
  }) => {
    await page.goto(
      "/lightning/r/Commission_Statement__c/" + dec.Id + "/view",
      {
        waitUntil: "domcontentloaded",
        timeout: 90000
      }
    );
    await shellUp(page);

    const details = page.getByRole("tab", { name: "Details" });
    if (await details.isVisible().catch(() => false)) {
      await details.click();
      await page.waitForTimeout(2500);
    }
    const body = (await page.evaluate(() => document.body.innerText)).replace(
      /\s+/g,
      " "
    );
    console.log("RECORD_DUMP>>>" + body.slice(0, 1200) + "<<<");

    // Was die zugewiesene Layout-Seite tatsächlich rendert (Dump 2026-12-06,
    // gemessen): Abrechnungs-Nr, Owner, Abrechnungsmonat. Total/Status/Team
    // liegen NICHT im Layout — die Total-Abnahme läuft über die Finanz-Ansicht
    // (AC11-Test), die Positions-Listen über die Apex-Tests (ac1/ac2/ac12).
    expect(body).toContain(dec.Name); // Auto-Nr. CS-xxxxxx
    expect(body).toContain("Abrechnungsmonat");
    expect(body).toMatch(/01\.12\.2026/); // December-Fixture, Locale-Format gemessen
    expect(body).toContain("devops-agent"); // Owner = Rep (AC10-Ownership sichtbar)
  });
});
