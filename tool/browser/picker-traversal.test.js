import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { after, before, test } from 'node:test';
import { chromium } from 'playwright-core';

const lab = new URL('../../build/site/kata/app/index.html', import.meta.url);
const fixture = new URL(
  '../../example/test/fixtures/picker_traversal.json',
  import.meta.url,
);
const scenarios = JSON.parse(await readFile(fixture, 'utf8'));
const hosts = { dropdown: 'picker', palette: 'commands', tags: 'tags' };

let browser;
before(async () => {
  browser = await chromium.launch({ channel: 'chrome', chromiumSandbox: true });
});
after(async () => browser?.close());

for (const { name, host, steps } of scenarios) {
  test(name, async (t) => {
    const page = await browser.newPage();
    t.after(() => page.close());
    page.setDefaultTimeout(5000);
    await page.goto(lab.href);
    await page.locator('#lab').waitFor({ state: 'visible' });

    const id = hosts[host];
    const targets = {
      before: page.locator(`#${id}-title a`),
      trigger: page.locator(`#${id}-trigger`),
      editor: page.locator(`#${id}-search`),
      close: page.locator('#commands-close'),
      tag: page.getByRole('button', { name: 'Remove Atlas' }),
      after: page.locator(`section[aria-labelledby="${id}-title"] summary`),
    };

    // The initial focus is the only programmatic move. Chrome performs Tab
    // traversal, including the implicit focus change when a dialog closes.
    await targets.trigger.focus();
    for (const { key, input, focus, open, selection } of steps) {
      if (key) {
        await page.keyboard.press(key);
      } else {
        await targets.editor.fill(input);
      }
      if (selection) {
        assert.equal(await targets.trigger.textContent(), selection);
      }
      assert.equal(
        await targets.editor.isVisible(),
        open,
        `Editor visibility after ${key}`,
      );
      const destination = targets[focus];
      const focused = await destination.evaluate(
        (node) => node === document.activeElement,
      );
      assert.ok(focused, `Expected focus on ${focus} after ${key}`);
    }
  });
}
