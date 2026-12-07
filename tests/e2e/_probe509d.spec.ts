import { test } from "@playwright/test";
import { openRecordPage } from "./record-page";
import fs from "node:fs";

/**
 * [SCRUM-509 probe-d] Nach dem 512-Ne-Deploy (0AfWU00000djZb30AE) rendert das
 * Panel weiterhin keine Werte. Diese Probe schliesst die beiden offenen
 * Messluecken:
 *   (a) SPAET-RENDERING: 25 s zusaetzliche Wartezeit nach dem letzten Label —
 *       kommen die Werte voellspaet an (Aura-Cold-Start), kippen die Marker.
 *   (b) JS-FEHLER: Browser-Console (error/warning) + pageerror werden mit
 *       geschnitten — ein werfender connected()-Hook oder Deserialisierungs-
 *       fehler des Aura-Runtime muesste sich dort zeigen.
 * Ergebnis deterministisch nach Scratch-Datei (Reporter-sicher).
 */

const REQ_ID = "a0RWU00000Aocyn2AB"; // DRQ-0003
const OUT =
  "/home/fino/.hermes/profiles/tester-agent/cache/scratch/probe509d.json";

test("[SCRUM-512 probe-d] late-render + console forensics", async ({
  page
}) => {
  const consoleMsgs: string[] = [];
  const pageErrors: string[] = [];
  page.on("console", (msg) => {
    const t = msg.type();
    if (t === "error" || t === "warning")
      consoleMsgs.push(`${t}: ${msg.text().slice(0, 400)}`);
  });
  page.on("pageerror", (err) => pageErrors.push(String(err).slice(0, 400)));

  await openRecordPage(page, `/lightning/r/Discount_Request__c/${REQ_ID}/view`);
  await page
    .getByText("Approval history")
    .first()
    .waitFor({ state: "visible", timeout: 30000 });

  // (a) SPAET-RENDERING ausschliessen / messen:
  await page.waitForTimeout(25000);

  const dom = await page.evaluate(() => {
    function* walk(root: ParentNode): Generator<Element> {
      for (const el of Array.from(root.querySelectorAll("*"))) {
        yield el;
        const sr = (el as unknown as { shadowRoot: ShadowRoot | null })
          .shadowRoot;
        if (sr) yield* walk(sr);
      }
    }
    let panel: Element | null = null;
    for (const el of walk(document)) {
      if (!panel && /discount-approval-panel/i.test(el.tagName || ""))
        panel = el;
    }
    if (!panel) return { panel: "NOT FOUND" };
    const sr = (panel as unknown as { shadowRoot: ShadowRoot | null })
      .shadowRoot;
    const root: ParentNode = sr || panel;
    const text = root.textContent || "";
    let tbodyRows = -1;
    for (const el of Array.from(root.querySelectorAll("*"))) {
      if (el.tagName === "TBODY") tbodyRows = el.querySelectorAll("TR").length;
    }
    return {
      panel: panel.tagName,
      shadowOpen: !!sr,
      text: text.slice(0, 2500),
      tbodyRows,
      marker: {
        OPP: text.includes("RB-6 share probe"),
        PCT: /\b20\b/.test(text),
        PENDING: text.includes("Pending"),
        APPROVER: text.includes("Meerwais Osmani"),
        DASH: /-\s/.test(text),
        SUBMITTED: text.includes("Submitted")
      }
    };
  });

  fs.writeFileSync(
    OUT,
    JSON.stringify(
      { consoleMsgs, pageErrors, dom, at: new Date().toISOString() },
      null,
      1
    )
  );
  console.log("PROBE_D_DONE");
});
