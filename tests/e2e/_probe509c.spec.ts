import { test } from "@playwright/test";

/**
 * [PROBE-509c] DOM-Messung: Welches Element rendert die Panel-Labels und
 * was geben die Bindings wirklich aus? Payload ist voll (509b gemessen),
 * Labels rendern, Werte leer, '-'-Fallback fehlt — Widerspruch.
 * Shadow-piercing-Walk findet das c-discount-approval-panel-Element und
 * dumpft seine gerenderte Struktur.
 */

const REQ_ID = "a0RWU00000Aocyn2AB"; // DRQ-0003

test("[PROBE-509c] Panel-DOM messen", async ({ page }) => {
  await page.goto(`/lightning/r/Discount_Request__c/${REQ_ID}/view`, {
    waitUntil: "domcontentloaded",
    timeout: 60000
  });
  await page
    .locator("div.slds-global-header, one-appnav")
    .first()
    .waitFor({ state: "visible", timeout: 60000 });
  await page
    .getByText("Approval history")
    .first()
    .waitFor({ state: "visible", timeout: 30000 });
  await page.waitForTimeout(5000);

  const info = await page.evaluate(() => {
    function* walkShadow(root: ParentNode): Generator<Element> {
      for (const el of Array.from(root.querySelectorAll("*"))) {
        yield el;
        const sr = (el as any).shadowRoot;
        if (sr) yield* walkShadow(sr);
      }
    }
    let panel: Element | null = null;
    let labelHost: Element | null = null;
    for (const el of walkShadow(document)) {
      if (!panel && /discount-approval-panel/i.test(el.tagName || ""))
        panel = el;
      if (
        !labelHost &&
        (el.textContent || "").includes("Requested discount") &&
        (el.textContent || "").length < 400
      ) {
        labelHost = el;
      }
    }
    const chain: string[] = [];
    let cur: Element | null = labelHost;
    while (cur && chain.length < 8) {
      chain.unshift(cur.tagName || "?");
      cur =
        cur.parentElement ||
        ((cur.getRootNode() as any).host as Element) ||
        null;
    }
    return {
      panelTag: panel ? panel.tagName : "NOT FOUND",
      panelShadowOpen: panel ? !!(panel as any).shadowRoot : false,
      panelHTML: panel
        ? ((panel as any).shadowRoot?.innerHTML || panel.outerHTML || "").slice(
            0,
            3500
          )
        : "",
      labelChain: chain.join(" > "),
      labelText: labelHost
        ? (labelHost.textContent || "").slice(0, 300)
        : "none"
    };
  });

  console.log(
    "PANEL_TAG:",
    info.panelTag,
    "| SHADOW_OPEN:",
    info.panelShadowOpen
  );
  console.log("LABEL_CHAIN:", info.labelChain);
  console.log("LABEL_TEXT:", info.labelText);
  console.log("PANEL_HTML:", info.panelHTML);
});
