import { test } from "@playwright/test";

/**
 * [PROBE-509b] Round 3: Warum rendert das Panel Labels ohne Werte?
 * Anon-Apex (CLI-User) liefert den Vollen Payload — also entweder bekommt
 * der Browser einen anderen Payload oder die Org-LWC weicht vom Branch ab.
 * Hier: fetch+XHR-Interceptor, damit die Aura-Antwort von
 * DiscountApprovalController.load im Klartext gemessen wird.
 */

const REQ_ID = "a0RWU00000Aocyn2AB"; // DRQ-0003

test("[PROBE-509b] Aura-Payload des Panels messen", async ({ page }) => {
  await page.addInitScript(() => {
    (window as any).__AURA_LOG = [];
    const push = (url: string, req: string, body: string) => {
      (window as any).__AURA_LOG.push({
        url: url.slice(0, 140),
        req: (req || "").slice(0, 3000),
        body: (body || "").slice(0, 4000)
      });
    };
    const origFetch = window.fetch;
    window.fetch = async (...args: any[]) => {
      const resp = await (origFetch as any)(...args);
      try {
        const url =
          typeof args[0] === "string" ? args[0] : (args[0] as any).url;
        if (/aura|sfservices/i.test(url)) {
          const reqBody =
            typeof args[1]?.body === "string"
              ? args[1].body
              : args[1]?.body instanceof URLSearchParams
                ? args[1].body.toString()
                : "";
          resp
            .clone()
            .text()
            .then((t: string) => push(url, reqBody, t));
        }
      } catch (e) {}
      return resp;
    };
    const origOpen = XMLHttpRequest.prototype.open;
    const origSend = XMLHttpRequest.prototype.send;
    (XMLHttpRequest.prototype as any).open = function (
      method: string,
      url: string | number,
      ...rest: any[]
    ) {
      (this as any).__url = String(url);
      return (origOpen as any).call(this, method, url, ...rest);
    };
    (XMLHttpRequest.prototype as any).send = function (...args: any[]) {
      try {
        const url = (this as any).__url || "";
        if (/aura|sfservices/i.test(url)) {
          const reqBody = typeof args[0] === "string" ? args[0] : "";
          this.addEventListener("load", () => {
            try {
              push(url, reqBody, this.responseText || "");
            } catch (e) {}
          });
        }
      } catch (e) {}
      return (origSend as any).apply(this, args);
    };
  });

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
  await page.waitForTimeout(6000);

  const info = await page.evaluate(() => {
    const log = (window as any).__AURA_LOG || [];
    const panels = document.querySelectorAll("c-discount-approval-panel");
    let shadowText = "";
    if (panels.length) {
      shadowText = ((panels[0].shadowRoot as any)?.innerText || "")
        .replace(/\s+/g, " ")
        .slice(0, 1200);
    }
    const loadCalls = log.filter((e: any) =>
      /DiscountApprovalController|canDecide|withoutDiscountAmount|DRQ-0003/i.test(
        e.url + (e.req || "") + (e.body || "")
      )
    );
    return {
      auraCalls: log.length,
      loadCalls: loadCalls.slice(0, 3),
      panelCount: panels.length,
      shadowText
    };
  });

  console.log("AURA_CALLS:", info.auraCalls, "| PANELS:", info.panelCount);
  for (const c of info.loadCalls) {
    console.log("LOAD_URL:", c.url);
    console.log("LOAD_REQ:", (c.req || "").slice(0, 1500));
    console.log("LOAD_BODY:", (c.body || "").slice(0, 2500));
  }
  console.log("SHADOW_TEXT:", info.shadowText);
});
