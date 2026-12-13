import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { fileURLToPath } from 'node:url';
import { after, before, test } from 'node:test';
import { chromium } from 'playwright-core';
import { checkComposition } from './composition.js';

const build = new URL('../../experiments/jaspr/build/', import.meta.url);
const fixture = new URL(
  '../../example/test/fixtures/picker_traversal.json',
  import.meta.url,
);
const scenarios = JSON.parse(await readFile(fixture, 'utf8'));
const origin = 'https://trial.invalid/';

let browser;
before(async () => {
  browser = await chromium.launch({ channel: 'chrome', chromiumSandbox: true });
});
after(async () => browser?.close());

async function load(t, { defer = false } = {}) {
  const page = await browser.newPage();
  const errors = [];
  page.on('pageerror', (error) => errors.push(error.message));
  page.on('console', (message) => {
    if (message.type() === 'error') errors.push(message.text());
  });
  t.after(async () => {
    await page.close();
    assert.deepEqual(errors, []);
  });
  page.setDefaultTimeout(5000);

  // Serve only the three real build artifacts, without a running dev server.
  const ready = Promise.withResolvers();
  if (!defer) ready.resolve();
  await page.route('**/*', async (route) => {
    const name = route.request().url().slice(origin.length) || 'index.html';
    if (name === 'main.client.dart.js') await ready.promise;
    if (!['index.html', 'trial.css', 'main.client.dart.js'].includes(name)) {
      return route.fulfill({ status: 404 });
    }
    await route.fulfill({ path: fileURLToPath(new URL(name, build)) });
  });
  await page.goto(origin, { waitUntil: 'commit' });
  if (defer) {
    await page.locator('#trigger').waitFor();
    const trigger = await page.locator('#trigger').elementHandle();
    assert.equal(await trigger.textContent(), 'Choose a project');
    assert.equal(await trigger.getAttribute('aria-expanded'), 'false');
    await trigger.focus();
    ready.resolve();
    await page.locator('html[data-ready]').waitFor();
    assert.ok(await trigger.evaluate((node) => node === document.activeElement));
  } else {
    await page.locator('html[data-ready]').waitFor();
  }
  return page;
}

test('hydration preserves the original focused server button', async (t) => {
  const page = await load(t, { defer: true });
  await page.keyboard.press('Enter');
  assert.equal(await page.locator(':focus').getAttribute('id'), 'editor');
});

for (const { name, steps } of scenarios.filter(({ host }) => host === 'dropdown')) {
  test(name, async (t) => {
    const page = await load(t);
    await page.locator('#trigger').focus();
    for (const { key, input, open, focus, selection } of steps) {
      if (key) {
        await page.keyboard.press(key);
      } else {
        await page.locator('#editor').fill(input);
      }
      if (selection) {
        assert.equal(await page.locator('#trigger').textContent(), selection);
      }
      assert.equal(await page.locator('#editor').isVisible(), open, key);
      assert.equal(await page.locator(':focus').getAttribute('id'), focus, key);
    }
  });
}

test('disabled results reject clicks and commits, arrows skip them', async (t) => {
  const page = await load(t);
  await page.locator('#trigger').click();
  const editor = page.getByRole('combobox', { name: 'Search projects' });
  const active = () => editor.getAttribute('aria-activedescendant');
  assert.equal(await active(), 'option-atlas');
  const disabled = page.locator('#option-lumen');
  assert.equal(await disabled.getAttribute('aria-disabled'), 'true');
  await disabled.click({ force: true });
  assert.equal(await active(), 'option-atlas');
  await editor.press('ArrowDown');
  assert.equal(await active(), 'option-orbit');
  await editor.fill('lum');
  assert.equal(await active(), null);
  await editor.press('Enter');
  assert.ok(await editor.isVisible());
  await editor.fill('none');
  assert.equal(await page.getByRole('status').textContent(), 'No projects found');
  await editor.fill(' ORB ');
  assert.equal(await active(), 'option-orbit');
  await editor.press('Enter');
  assert.equal(await page.locator('#trigger').textContent(), 'Orbit');
  await page.locator('#trigger').click();
  assert.equal(await page.locator('#option-orbit').getAttribute('aria-selected'), 'true');
  assert.equal(await editor.inputValue(), '');
});

test('remounting discards the previous selection and editor', async (t) => {
  const page = await load(t);
  await page.locator('#trigger').click();
  await page.locator('#option-orbit').click();
  assert.equal(await page.locator('#trigger').textContent(), 'Orbit');
  await page.locator('#trigger').click();
  await page.locator('#after').click();
  assert.equal(await page.locator('#trigger').count(), 0);
  await page.locator('#after').click();
  assert.equal(await page.locator('#trigger').textContent(), 'Choose a project');
  await page.locator('#trigger').click();
  await page.keyboard.press('ArrowDown');
  assert.equal(await page.locator('#editor').getAttribute('aria-activedescendant'), 'option-orbit');
});

test('the Jaspr editor filters once composition finishes', async (t) => {
  const page = await load(t);
  await checkComposition(
    page,
    page.locator('#trigger'),
    page.locator('#editor'),
    'option-',
  );
});
