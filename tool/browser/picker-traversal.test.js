import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { after, before, test } from 'node:test';
import { launchKeyboardBrowser, pressPickerKey } from './keyboard-browser.js';

const lab = new URL('../../build/site/kata/app/index.html', import.meta.url);
const fixture = new URL(
  '../../example/test/fixtures/picker_traversal.json',
  import.meta.url,
);
const scenarios = JSON.parse(await readFile(fixture, 'utf8'));
const hosts = { dropdown: 'picker', palette: 'commands', tags: 'tags' };

let browser;
let visitsLinks;
before(async () => {
  ({ browser, visitsLinks } = await launchKeyboardBrowser());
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
      before: visitsLinks
        ? page.locator(`#${id}-title a`)
        : page.locator(
            `section:has(+ section[aria-labelledby="${id}-title"]) summary`,
          ),
      trigger: page.locator(`#${id}-trigger`),
      editor: page.locator(`#${id}-search`),
      close: page.locator('#commands-close'),
      tag: page.getByRole('button', { name: 'Remove Atlas' }),
      after: page.locator(`section[aria-labelledby="${id}-title"] summary`),
    };

    // The initial focus is the only programmatic move. The engine performs Tab
    // traversal, including the implicit focus change when a dialog closes.
    await targets.trigger.focus();
    for (const { key, input, focus, open, selection } of steps) {
      if (key) {
        await pressPickerKey(page, key);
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

for (const [fragment, target] of Object.entries({
  list: 'projects',
  picker: 'picker-trigger',
  commands: 'commands-trigger',
  tags: 'tags-trigger',
})) {
  test(`opening #${fragment} sends the first key to its control`, async (t) => {
    const page = await browser.newPage();
    t.after(() => page.close());
    await page.goto(`${lab.href}#${fragment}`);

    assert.equal(await page.evaluate(() => document.activeElement.id), target);
    await page.keyboard.press('Space');

    if (fragment === 'list') {
      const selected = page.locator('#projects [aria-selected=true]');
      assert.equal(await selected.getAttribute('id', { timeout: 1500 }), 'atlas');
    } else {
      assert.equal(
        await page.evaluate(() => document.activeElement.id),
        `${fragment}-search`,
      );
    }
  });
}

test('a late load event preserves focus that already moved', async (t) => {
  const page = await browser.newPage();
  t.after(() => page.close());
  await page.addInitScript(() => {
    window.addEventListener('load', () => document.querySelector('#theme').focus());
  });

  await page.goto(`${lab.href}#list`);
  assert.equal(await page.evaluate(() => document.activeElement.id), 'theme');
});
