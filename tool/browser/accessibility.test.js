import assert from 'node:assert/strict';
import { after, before, test } from 'node:test';
import { chromium } from 'playwright-core';
import { checkComposition } from './composition.js';

const lab = new URL('../../build/site/kata/app/index.html', import.meta.url);
let browser;

before(async () => {
  browser = await chromium.launch({ channel: 'chrome', chromiumSandbox: true });
});
after(async () => browser?.close());

function property(node, name) {
  return node.properties.find((entry) => entry.name === name)?.value;
}

async function openExample(t, fragment) {
  const page = await browser.newPage();
  t.after(() => page.close());
  const session = await page.context().newCDPSession(page);
  await session.send('Accessibility.enable');
  await page.goto(`${lab.href}#${fragment}`);
  await page.keyboard.press('Space');
  await page.keyboard.press('ArrowDown');

  const { nodes } = await session.send('Accessibility.getFullAXTree');
  return nodes.filter((node) => !node.ignored);
}

function activeOption(nodes, control) {
  const targets = property(control, 'activedescendant')?.relatedNodes;
  assert.equal(targets?.length, 1, 'Expected one active descendant');
  const option = nodes.find(
    (node) => node.backendDOMNodeId === targets[0].backendDOMNodeId,
  );
  assert.equal(option?.role.value, 'option');
  return option;
}

test('the list exposes focus, selection and disabled state independently', async (t) => {
  const nodes = await openExample(t, 'list');
  const list = nodes.find((node) => node.role.value === 'listbox');
  assert.equal(list.name.value, 'Multi-select');
  assert.equal(property(list, 'focused').value, true);
  assert.equal(property(list, 'multiselectable').value, true);
  assert.equal(activeOption(nodes, list).name.value, 'Orbit');

  const options = nodes.filter((node) => node.role.value === 'option');
  const selected = options.filter((node) => property(node, 'selected').value);
  assert.equal(selected.length, 1);
  assert.match(selected[0].name.value, /^Atlas\b/);
  const archived = options.find((node) => node.name.value.startsWith('Lumen'));
  assert.equal(property(archived, 'disabled').value, true);
});

for (const [fragment, label, active] of [
  ['picker', 'Searchable picker', 'Orbit'],
  ['tags', 'Project tags', 'Orbit'],
  ['commands', 'Run a command', 'Clear recent events'],
]) {
  test(`#${fragment} exposes a named editor and result list`, async (t) => {
    const nodes = await openExample(t, fragment);
    const editor = nodes.find((node) => node.role.value === 'combobox');
    assert.equal(editor.name.value, label);
    assert.equal(property(editor, 'focused').value, true);
    assert.equal(property(editor, 'expanded').value, true);

    const [target] = property(editor, 'controls').relatedNodes;
    const results = nodes.find(
      (node) => node.backendDOMNodeId === target.backendDOMNodeId,
    );
    assert.equal(results?.role.value, 'listbox');
    assert.equal(results.name.value, label);
    assert.equal(property(results, 'multiselectable').value, fragment === 'tags');
    assert.equal(activeOption(nodes, editor).name.value, active);
  });
}

test('the active descendant follows committed composition text', async (t) => {
  const page = await browser.newPage();
  t.after(() => page.close());
  await page.goto(lab.href);
  await checkComposition(
    page,
    page.locator('#picker-trigger'),
    page.locator('#picker-search'),
    { initial: 'picker-option-0', match: 'picker-option-1' },
  );
});

test('composing a disabled command cannot run the previous command', async (t) => {
  const page = await browser.newPage();
  t.after(() => page.close());
  await page.goto(lab.href);
  await page.locator('#commands-trigger').click();
  const session = await page.context().newCDPSession(page);
  const editor = page.locator('#commands-search');
  const active = () => editor.getAttribute('aria-activedescendant');

  await session.send('Input.imeSetComposition', {
    text: 'export',
    selectionStart: 6,
    selectionEnd: 6,
  });
  assert.equal(await active(), 'commands-option-0');
  await session.send('Input.insertText', { text: 'export' });
  assert.equal(await active(), null);

  await page.keyboard.press('Enter');
  assert.ok(await editor.isVisible());
  assert.equal(await page.locator('#commands-result').textContent(), '');
});

test('the command dialog exposes one polite result status while filtering', async (t) => {
  const page = await browser.newPage();
  t.after(() => page.close());
  await page.goto(lab.href);
  const session = await page.context().newCDPSession(page);
  await session.send('Accessibility.enable');
  await page.locator('#commands-trigger').click();
  const editor = page.locator('#commands-search');
  const status = page.locator('#commands-popup').getByRole('status');
  const node = await status.elementHandle();
  for (const [query, message] of [
    ['', '3 matches'],
    ['export', 'No available matches'],
    ['private', 'No matches'],
    ['theme', '1 match'],
  ]) {
    await editor.fill(query);
    assert.equal(await node.textContent(), message);
    const { nodes } = await session.send('Accessibility.getFullAXTree');
    const regions = nodes.filter((entry) =>
      !entry.ignored && entry.role.value === 'status' &&
      entry.childIds.some((id) =>
        nodes.some((child) => child.nodeId === id && child.name.value === message),
      ),
    );
    assert.equal(regions.length, 1, message);
    assert.equal(property(regions[0], 'live').value, 'polite');
    assert.equal(property(regions[0], 'atomic').value, true);
  }
});
