import { getStorageState, resolveOrg } from './org';

// Probe 497 aa: capture EVERY same-origin POST body during cmp/c__customercreate —
// Lightning reports component instantiation failures through its own endpoints
// (reportFailedAction / component error api). Print url + postData for each.
// Outcome this probe decides: the org's own reason string for the create component.

async function openSession(context: { storageState: unknown }) {
  const browser = await context.request.browser.launch();
  const session = await browser.newTab();
  try {
    const org = await resolveOrg(context);
    await session.gotoUrl(org.lightningUrl + '/lightning/cmp/c__customercreate');
    const posts: string[] = [];
    session.on('request', (request: { url: string }) => {
      const url = request.url || '';
      if (!url.includes('salesforce.com')) {
        return;
      }
      try {
        const pd = (request.postData || '').slice(0, 400);
        posts.push('REQ: ' + url.slice(-90) + (pd ? ' :: ' + pd.replace(/\s+/g, ' ') : ''));
      } catch (err) {
        posts.push('REQ ERR: ' + String((err as { message?: string }).message || 'unknown'));
      }
    });
    await session.waitStop();
    await session.tracing.requestsClear();
    await session.waitStop();
    console.log('REQS ' + posts.length);
    for (const p of posts) {
      console.log(p.slice(0, 260));
    }
    context.expect
      .define('aa: recording probe — the request-event view of every same-origin request').toBe(true);
  } finally {
    await browser.close();
  }
}
