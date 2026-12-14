import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { after, before, test } from 'node:test';
import {
  checkEnterReturnsToTrigger,
  launchKeyboardBrowser,
  pressPickerKey,
} from './keyboard-browser.js';
import { checkImeKeys } from './composition.js';
import { checkPickerPaging } from './picker-paging.js';
import { assertActiveVisible, checkRestoredOption } from './picker-visibility.js';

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

test('revisiting the same example link focuses the control again', async (t) => {
  const page = await browser.newPage();
  t.after(() => page.close());
  await page.goto(`${lab.href}#picker`);
  const current = page.locator('nav a[href="#picker"]');
  const trigger = page.locator('#picker-trigger');
  const historyLength = await page.evaluate(() => history.length);

  await current.focus();
  await page.keyboard.press('Enter');
  assert.ok(await trigger.evaluate((node) => node === document.activeElement));
  await page.keyboard.press('Space');
  assert.ok(await page.locator('#picker-search').isVisible());
  await page.keyboard.press('Escape');

  await page.locator('#picker-title a').click();
  assert.ok(await trigger.evaluate((node) => node === document.activeElement));
  assert.equal(await page.evaluate(() => history.length), historyLength);
});

test('example navigation follows fragment aliases and browser history', async (t) => {
  const page = await browser.newPage();
  t.after(() => page.close());
  await page.goto(`${lab.href}#projects`);
  const current = page.locator('nav [aria-current="location"]');
  assert.equal(await current.count(), 1);
  assert.equal(await current.getAttribute('href'), '#list');

  await page.locator('nav a[href="#tags"]').click();
  await page.locator('#tags-trigger:focus').waitFor();
  assert.equal(await current.getAttribute('href'), '#tags');

  await page.goBack();
  await page.locator('#projects:focus').waitFor();
  assert.equal(await current.getAttribute('href'), '#list');
  await page.evaluate(() => { location.hash = '#unknown'; });
  await current.waitFor({ state: 'detached' });
});

test('the list and editor leave IME boundary keys to the browser', async (t) => {
  const page = await browser.newPage();
  t.after(() => page.close());
  await page.goto(lab.href);
  await checkImeKeys(page.locator('#projects'));
  await page.locator('#picker-trigger').click();
  await checkImeKeys(page.locator('#picker-search'));
});

async function readOptionDom(page, id) {
  return page.evaluate((pickerId) => {
    const input = document.getElementById(`${pickerId}-search`);
    const rows = [...document.getElementById(`${pickerId}-options`).children];
    return {
      activeDescendant: input.getAttribute('aria-activedescendant'),
      rows: rows.map((row) => ({
        id: row.id,
        label: row.textContent,
        hidden: row.hasAttribute('hidden'),
        active: row.classList.contains('active'),
        selected: row.getAttribute('aria-selected'),
      })),
    };
  }, id);
}

test('picker DOM attributes stay exact across search, move, commit, remove and reopen', async (t) => {
  const page = await browser.newPage();
  t.after(() => page.close());
  await page.goto(lab.href);
  await page.locator('#lab').waitFor({ state: 'visible' });

  await page.locator('#tags-trigger').click();
  let dom = await readOptionDom(page, 'tags');
  assert.equal(dom.activeDescendant, 'tags-option-0');
  assert.deepEqual(
    dom.rows.map((r) => [r.label, r.hidden, r.active, r.selected]),
    [
      ['Atlas', false, true, 'false'],
      ['Orbit', false, false, 'false'],
      ['Lumen', false, false, 'false'],
      ['Mesa', false, false, 'false'],
      ['Nova', false, false, 'false'],
    ],
  );

  // Move past disabled Lumen to Mesa, commit Orbit and Mesa.
  await page.keyboard.press('ArrowDown');
  await page.keyboard.press('Enter');
  await page.keyboard.press('ArrowDown');
  await page.keyboard.press('Enter');
  dom = await readOptionDom(page, 'tags');
  assert.equal(dom.activeDescendant, 'tags-option-3');
  assert.deepEqual(
    dom.rows.map((r) => [r.label, r.active, r.selected]),
    [
      ['Atlas', false, 'false'],
      ['Orbit', false, 'true'],
      ['Lumen', false, 'false'],
      ['Mesa', true, 'true'],
      ['Nova', false, 'false'],
    ],
  );

  // Narrow search to Atlas, then remove hidden Orbit via its chip.
  await page.locator('#tags-search').fill('at');
  dom = await readOptionDom(page, 'tags');
  assert.equal(dom.activeDescendant, 'tags-option-0');
  assert.deepEqual(
    dom.rows.map((r) => [r.label, r.hidden, r.active, r.selected]),
    [
      ['Atlas', false, true, 'false'],
      ['Orbit', true, false, 'true'],
      ['Lumen', true, false, 'false'],
      ['Mesa', true, false, 'true'],
      ['Nova', true, false, 'false'],
    ],
  );

  await page.getByRole('button', { name: 'Remove Orbit' }).click();
  await page.locator('#tags-search').fill('');
  dom = await readOptionDom(page, 'tags');
  assert.equal(dom.activeDescendant, 'tags-option-0');
  assert.deepEqual(
    dom.rows.map((r) => [r.label, r.hidden, r.active, r.selected]),
    [
      ['Atlas', false, true, 'false'],
      ['Orbit', false, false, 'false'],
      ['Lumen', false, false, 'false'],
      ['Mesa', false, false, 'true'],
      ['Nova', false, false, 'false'],
    ],
  );

  // Dismiss clears active state and aria-activedescendant; reopen restores at first selected (Mesa).
  await page.keyboard.press('Escape');
  dom = await readOptionDom(page, 'tags');
  assert.equal(dom.activeDescendant, null);
  assert.equal(dom.rows.some((r) => r.active), false);

  await page.locator('#tags-trigger').click();
  dom = await readOptionDom(page, 'tags');
  assert.equal(dom.activeDescendant, 'tags-option-3');
  assert.deepEqual(
    dom.rows.map((r) => [r.label, r.hidden, r.active, r.selected]),
    [
      ['Atlas', false, false, 'false'],
      ['Orbit', false, false, 'false'],
      ['Lumen', false, false, 'false'],
      ['Mesa', false, true, 'true'],
      ['Nova', false, false, 'false'],
    ],
  );
});

test('page keys navigate results while the editor keeps focus', async (t) => {
  const page = await browser.newPage();
  t.after(() => page.close());
  await page.goto(lab.href);
  await page.locator('#lab').waitFor({ state: 'visible' });
  await checkPickerPaging(page, 'picker', 'picker-option-3');
});

test('reopening reveals the saved choice in the full list', async (t) => {
  const page = await browser.newPage();
  t.after(() => page.close());
  await page.goto(lab.href);
  await checkRestoredOption(page, 'picker');
});

test('returning from the dialog close button reveals the active command', async (t) => {
  const page = await browser.newPage();
  t.after(() => page.close());
  await page.goto(lab.href);
  await page.locator('#commands-trigger').click();
  const editor = page.locator('#commands-search');
  const options = page.locator('#commands-options');
  await options.evaluate((list) => { list.style.height = '68px'; });
  await editor.press('ArrowDown');
  await assertActiveVisible(editor);

  await editor.press('Tab');
  assert.ok(await page.locator('#commands-close').evaluate((node) => node === document.activeElement));
  await options.evaluate((list) => { list.scrollTop = 0; });
  await page.keyboard.press('Shift+Tab');
  await assertActiveVisible(editor);
});

async function openPicker(t, id) {
  const page = await browser.newPage();
  t.after(() => page.close());
  await page.goto(lab.href);
  await page.locator(`#${id}-trigger`).click();
  return page;
}

test('held Enter commits a project without reopening the dropdown', async (t) => {
  const page = await openPicker(t, 'picker');
  await page.locator('#picker-search').fill('orb');
  await checkEnterReturnsToTrigger(page, 'picker');
  assert.equal(await page.locator('#picker-trigger').textContent(), 'Orbit');
});

test('held Enter runs a command once and leaves the dialog closed', async (t) => {
  const page = await openPicker(t, 'commands');
  await checkEnterReturnsToTrigger(page, 'commands');
  assert.equal(await page.locator('#commands-result').textContent(), 'Toggle theme');
});

test('held Enter on Close dismisses the dialog without running a command', async (t) => {
  const page = await openPicker(t, 'commands');
  await page.keyboard.press('Tab');
  await checkEnterReturnsToTrigger(page, 'commands');
  assert.equal(await page.locator('#commands-result').textContent(), '');
});

test('held Enter removes a tag without opening its picker', async (t) => {
  const page = await openPicker(t, 'tags');
  await page.keyboard.press('Enter');
  await page.keyboard.press('Escape');
  const tag = page.getByRole('button', { name: 'Remove Atlas' });
  await tag.focus();
  await checkEnterReturnsToTrigger(page, 'tags');
  assert.equal(await tag.count(), 0);
});
