import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { after, before, test } from 'node:test';
import { launchKeyboardBrowser } from './keyboard-browser.js';

const lab = new URL('../../build/site/kata/app/index.html', import.meta.url);
const fixture = new URL(
  '../../example/test/fixtures/list_keyboard.json',
  import.meta.url,
);
const scenarios = JSON.parse(await readFile(fixture, 'utf8'));

let browser;
before(async () => {
  ({ browser } = await launchKeyboardBrowser());
});
after(async () => browser?.close());

for (const { name, steps } of scenarios) {
  test(name, async (t) => {
    const page = await browser.newPage();
    t.after(() => page.close());
    page.setDefaultTimeout(5000);
    await page.goto(lab.href);
    const list = page.locator('#projects');
    await list.focus();

    for (const { key, repeat, active, anchor, selected, revision } of steps) {
      if (repeat) {
        await page.keyboard.down(key);
        await page.keyboard.down(key);
        await page.keyboard.up(key);
      } else {
        await page.keyboard.press(key);
      }

      assert.ok(await list.evaluate((node) => node === document.activeElement), key);
      assert.equal(await list.getAttribute('aria-activedescendant'), active, key);
      assert.equal(await page.locator('#anchor').textContent(), anchor ?? '—', key);
      const label = await page.locator('#revision').textContent();
      assert.equal(label, `Revision ${revision}`, key);
      const rows = list.locator('[aria-selected="true"]');
      const ids = await rows.evaluateAll((nodes) => nodes.map((row) => row.id));
      assert.deepEqual(ids, selected, key);
    }
  });
}
