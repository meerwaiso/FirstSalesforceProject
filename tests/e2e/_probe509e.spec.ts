import { test } from "@playwright/test";
import { openRecordPage } from "./record-page";
import fs from "node:fs";

/**
 * [SCRUM-512 probe-e]决定性 Messung: dient die Org ein VERALTETES compiliertes
 * Artefakt aus (trotz Ne-Deploy mit identischem Source), oder liegt der Fehler
 * im Runtime-Datenfluss?
 *
 * Methode: Das compilierte LWC-Bundle enthaelt das Template als JS-String.
 * Wir sammeln alle per <script>/fetch geladenen JS-Ressourcen der Seite,
 * holen sie node-seitig (page.request, gleiche Cookies) und suchen das Modul
 * mit 'Deal without the discount'. In diesem Modul pruefen wir auf die
 * Branch-JS-Marker: oppName / loadRequest / withoutDiscountAmount / '-'-Fallback.
 *
 * Ergebnis deterministisch nach Scratch-Datei.
 */

const REQUEST_ID = "a0RWU00000Aocyn2AB"; // DRQ-0003
const OUT =
  "/home/fino/.hermes/profiles/tester-agent/cache/scratch/probe509e.json";

test("[SCRUM-512 probe-e] served-bundle forensics", async ({ page }) => {
  const scriptUrls = new Set<string>();
  page.on("response", async (res) => {
    try {
      const url = res.url();
      const ct = res.headers()["content-type"] || "";
      if (
        (url.includes(".js") || ct.includes("javascript")) &&
        !url.includes("googleapis")
      )
        scriptUrls.add(url.split("?")[0]);
    } catch {
      /* ignore */
    }
  });

  await openRecordPage(
    page,
    `/lightning/r/Discount_Request__c/${REQUEST_ID}/view`
  );
  await page
    .getByText("Approval history")
    .first()
    .waitFor({ state: "visible", timeout: 30000 });
  await page.waitForTimeout(8000);

  // zusaetzlich: resource-Timing-Eintraege (fruehe Skripte)
  const perfUrls: string[] = await page.evaluate(() =>
    performance
      .getEntriesByType("resource")
      .map((e) => e.name)
      .filter((n) => n.includes(".js") || n.includes("jslibrary"))
  );
  for (const u of perfUrls) scriptUrls.add(u.split("?")[0]);

  const found: Array<{
    url: string;
    markers: Record<string, boolean>;
    len: number;
  }> = [];
  const checked: number[] = [];
  for (const url of Array.from(scriptUrls).slice(0, 400)) {
    try {
      const resp = await page.request.get(url);
      if (!resp.ok()) continue;
      const body = await resp.text();
      checked.push(body.length);
      if (body.includes("Deal without the discount")) {
        found.push({
          url: url.slice(0, 160),
          len: body.length,
          markers: {
            OPP_NAME: body.includes("oppName"),
            LOAD_REQUEST: body.includes("loadRequest"),
            WITHOUT_DISCOUNT: body.includes("withoutDiscountAmount"),
            DASH_FALLBACK: body.includes("'-'") || body.includes('"-"'),
            DATA_ASSIGN: body.includes("this.data") || body.includes(".data ="),
            TEMPLATE_STRING: true
          }
        });
      }
    } catch {
      /* ignore */
    }
  }

  fs.writeFileSync(
    OUT,
    JSON.stringify(
      {
        scriptsSeen: scriptUrls.size,
        scriptsChecked: checked.length,
        templateModuleFound: found.length,
        found,
        at: new Date().toISOString()
      },
      null,
      1
    )
  );
  console.log("PROBE_E_DONE");
});
