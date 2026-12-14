import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { fileURLToPath } from 'node:url';
import { after, before, test } from 'node:test';
import {
  checkEnterReturnsToTrigger,
  launchKeyboardBrowser,
  pressPickerKey,
} from './keyboard-browser.js';
import { checkComposition, checkImeKeys } from './composition.js';
import { checkPickerPaging } from './picker-paging.js';
import { assertActiveVisible, checkRestoredOption } from './picker-visibility.js';

const build = new URL('../../experiments/jaspr/build/', import.meta.url);
const fixture = new URL(
  '../../example/test/fixtures/picker_traversal.json',
  import.meta.url,
);
const scenarios = JSON.parse(await readFile(fixture, 'utf8'));
const origin = 'https://trial.invalid/';

let browser;
let visitsLinks;
before(async () => {
  ({ browser, visitsLinks } = await launchKeyboardBrowser());
});
after(async () => browser?.close());

async function load(t, { deferFocus, controlled = false } = {}) {
  const directory = controlled ? new URL('controlled/', build) : build;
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
  if (!deferFocus) ready.resolve();
  await page.route('**/*', async (route) => {
    const name = route.request().url().slice(origin.length) || 'index.html';
    if (name === 'main.client.dart.js') await ready.promise;
    if (!['index.html', 'trial.css', 'main.client.dart.js'].includes(name)) {
      return route.fulfill({ status: 404 });
    }
    await route.fulfill({ path: fileURLToPath(new URL(name, directory)) });
  });
  await page.goto(origin, { waitUntil: 'commit' });
  if (deferFocus) {
    const trigger = await page.locator(`#${deferFocus}-trigger`).elementHandle();
    const status = await page.locator(`#${deferFocus}-status`).elementHandle();
    assert.equal(await status.textContent(), '');
    const expected = deferFocus === 'city'
      ? 'Choisir une ville'
      : controlled ? 'Orbit' : 'Choose a project';
    assert.equal(await trigger.textContent(), expected);
    assert.equal(await trigger.getAttribute('aria-expanded'), 'false');
    assert.equal(await trigger.getAttribute('type'), 'button');
    await trigger.focus();
    ready.resolve();
    await page.locator('html[data-ready]').waitFor();
    assert.ok(await trigger.evaluate((node) => node === document.activeElement));
    assert.ok(await status.evaluate((node) => node.isConnected));
  } else {
    await page.locator('html[data-ready]').waitFor();
  }
  return page;
}

const fields = [
  { id: 'source', before: 'before', after: 'destination-trigger' },
  { id: 'destination', before: 'source-trigger', after: 'after' },
];

for (const field of fields) {
  const { id, before, after } = field;
  test(`hydration preserves the original focused ${id} button`, async (t) => {
    const page = await load(t, { deferFocus: id });
    await page.keyboard.press('Enter');
    assert.equal(await page.locator(':focus').getAttribute('id'), `${id}-editor`);
  });

  for (const { name, steps } of scenarios.filter(({ host }) => host === 'dropdown')) {
    test(`${id} / ${name}`, async (t) => {
      const page = await load(t);
      const trigger = page.locator(`#${id}-trigger`);
      const editor = page.locator(`#${id}-editor`);
      const stops = { before, after, trigger: `${id}-trigger`, editor: `${id}-editor` };
      await trigger.focus();
      for (const { key, input, open, focus, selection } of steps) {
        if (key) {
          await pressPickerKey(page, key);
        } else {
          await editor.fill(input);
        }
        if (selection) {
          assert.equal(await trigger.textContent(), selection);
        }
        assert.equal(await editor.isVisible(), open, key);
        if (!visitsLinks && stops[focus] === 'before') {
          // The help link is the only earlier stop. Skipping it must leave
          // the page, rather than merely blurring the editor inside it.
          assert.equal(await page.evaluate(() => document.hasFocus()), false);
        } else {
          assert.equal(await page.locator(':focus').getAttribute('id'), stops[focus], key);
        }
      }
    });
  }
}

test('disabled results reject clicks and commits, arrows skip them', async (t) => {
  const page = await load(t);
  await page.locator('#source-trigger').click();
  const editor = page.getByRole('combobox', { name: 'Source project' });
  const active = () => editor.getAttribute('aria-activedescendant');
  assert.equal(await active(), 'source-option-0');
  const disabled = page.locator('#source-option-1');
  assert.equal(await disabled.getAttribute('aria-disabled'), 'true');
  await disabled.click({ force: true });
  assert.equal(await active(), 'source-option-0');
  await editor.press('ArrowDown');
  assert.equal(await active(), 'source-option-2');
  await editor.fill('lum');
  assert.equal(await active(), null);
  assert.equal(await page.locator('#source-status').textContent(), 'All matching projects are archived');
  await editor.press('Enter');
  assert.ok(await editor.isVisible());
  await editor.fill('none');
  assert.equal(await page.locator('#source-status').textContent(), 'No projects found');
  await editor.fill(' ORB ');
  assert.equal(await active(), 'source-option-2');
  await editor.press('Enter');
  assert.equal(await page.locator('#source-trigger').textContent(), 'Orbit');
  await page.locator('#source-trigger').click();
  assert.equal(
    await page.locator('#source-option-2').getAttribute('aria-selected'),
    'true',
  );
  assert.equal(await editor.inputValue(), '');
});

test('arrows reveal the active option even at a scroll boundary', async (t) => {
  const page = await load(t);
  await page.addStyleTag({
    content: '#source-options { height: 68px; overflow: auto; }',
  });
  await page.locator('#source-trigger').click();
  const editor = page.locator('#source-editor');
  const options = page.locator('#source-options');
  const visible = () => options.evaluate((list) => {
    const row = list.querySelector('.active').getBoundingClientRect();
    const bounds = list.getBoundingClientRect();
    return row.top >= bounds.top && row.bottom <= bounds.bottom;
  });

  await page.keyboard.press('ArrowDown');
  assert.equal(await editor.getAttribute('aria-activedescendant'), 'source-option-2');
  assert.ok(await visible());

  await options.evaluate((list) => { list.scrollTop = 0; });
  assert.equal(await visible(), false);
  await page.keyboard.press('ArrowDown');
  assert.ok(await visible());
  assert.ok(await editor.evaluate((node) => node === document.activeElement));
  await page.keyboard.press('Enter');
  assert.equal(await page.locator('#source-trigger').textContent(), 'Orbit');
});

test('remounting discards the previous selection and editor', async (t) => {
  const page = await load(t);
  await page.locator('#source-trigger').click();
  await page.locator('#source-option-2').click();
  assert.equal(await page.locator('#source-trigger').textContent(), 'Orbit');
  await page.locator('#source-trigger').click();
  await page.locator('#after').click();
  assert.equal(await page.locator('#source-trigger').count(), 0);
  await page.locator('#after').click();
  assert.equal(await page.locator('#source-trigger').textContent(), 'Choose a project');
  await page.locator('#source-trigger').click();
  await page.keyboard.press('ArrowDown');
  assert.equal(
    await page.locator('#source-editor').getAttribute('aria-activedescendant'),
    'source-option-2',
  );
});

test('the Jaspr editor filters once composition finishes', async (t) => {
  if (browser.browserType().name() !== 'chromium') {
    return t.skip('Composition input uses the Chrome DevTools Protocol');
  }
  const page = await load(t);
  await checkComposition(
    page,
    page.locator('#source-trigger'),
    page.locator('#source-editor'),
    { initial: 'source-option-0', match: 'source-option-2' },
  );
});

test('unmounting the source preserves destination identity and selection', async (t) => {
  const page = await load(t);
  const source = page.locator('#source-trigger');
  const destination = page.locator('#destination-trigger');
  const original = await destination.elementHandle();

  await source.click();
  await page.locator('#source-option-0').click();
  await destination.click();
  const editor = page.getByRole('combobox', { name: 'Destination project' });
  await editor.fill('orb');
  assert.equal(await editor.getAttribute('aria-controls'), 'destination-options');
  assert.equal(
    await editor.getAttribute('aria-activedescendant'),
    'destination-option-2',
  );
  await page.keyboard.press('Enter');
  assert.equal(await source.textContent(), 'Atlas');
  assert.equal(await destination.textContent(), 'Orbit');

  await page.locator('#after').click();
  assert.equal(await source.count(), 0);
  assert.ok(await original.evaluate((node) => node.isConnected));
  await page.locator('#after').click();
  assert.equal(await source.textContent(), 'Choose a project');
  assert.equal(await destination.textContent(), 'Orbit');
  assert.ok(await original.evaluate((node) => node.isConnected));

  await destination.click();
  assert.equal(await editor.inputValue(), '');
  assert.equal(
    await page.locator('#destination-option-2').getAttribute('aria-selected'),
    'true',
  );
  const ids = await page
    .locator('[id]')
    .evaluateAll((nodes) => nodes.map((node) => node.id));
  assert.equal(new Set(ids).size, ids.length);
});

test('switching fields abandons the previous draft and keeps the new focus', async (t) => {
  const page = await load(t);
  await page.setViewportSize({ width: 360, height: 800 });
  const source = page.getByRole('button', { name: 'Source project, Choose a project' });
  const destination = page.getByRole('button', {
    name: 'Destination project, Choose a project',
  });

  await source.click();
  await page.locator('#source-editor').fill('orb');
  await destination.click();
  assert.equal(await page.locator('#source-editor').count(), 0);
  assert.equal(await page.locator(':focus').getAttribute('id'), 'destination-editor');
  assert.equal(await page.locator('#destination-editor').inputValue(), '');
  await page.keyboard.press('Shift+Tab');
  assert.equal(await page.locator(':focus').getAttribute('id'), 'source-trigger');
  await page.keyboard.press('Enter');
  assert.equal(await page.locator('#source-editor').inputValue(), '');
  assert.ok(await page.evaluate(() => document.body.scrollWidth <= innerWidth));
});

test('an external open and search in one turn focus the filtered editor', async (t) => {
  const page = await load(t, { controlled: true, deferFocus: 'source' });
  await page.locator('#search').click();
  const editor = page.locator('#source-editor');
  assert.equal(await editor.inputValue(), 'or');
  assert.equal(await editor.getAttribute('aria-activedescendant'), 'source-option-1');
  assert.ok(await editor.evaluate((node) => node === document.activeElement));

  await editor.fill('at');
  // Run the parent action without moving focus away from the edited field.
  await page.locator('#search').evaluate((button) => button.click());
  assert.equal(await editor.inputValue(), 'or');
  await page.keyboard.press('Enter');
  assert.equal(await page.locator(':focus').getAttribute('id'), 'source-trigger');
});

test('a parent can move focus elsewhere in the same turn as open and search', async (t) => {
  const page = await load(t, { controlled: true, deferFocus: 'source' });
  await page.evaluate(() => {
    document.querySelector('#search').click();
    document.querySelector('#city-trigger').focus();
  });

  const editor = page.locator('#source-editor');
  assert.equal(await editor.inputValue(), 'or');
  assert.equal(await editor.getAttribute('aria-activedescendant'), 'source-option-1');
  assert.equal(await page.locator(':focus').getAttribute('id'), 'city-trigger');

  await editor.focus();
  await page.keyboard.press('Escape');
  assert.equal(await page.locator(':focus').getAttribute('id'), 'source-trigger');
});

test('committing a choice respects the next field focused by the parent', async (t) => {
  const page = await load(t);
  await page.locator('#source-trigger').click();
  await page.evaluate(() => {
    document.querySelector('#source-option-2').click();
    document.querySelector('#destination-trigger').focus();
  });

  assert.equal(await page.locator('#source-trigger').textContent(), 'Orbit');
  assert.equal(await page.locator('#source-editor').count(), 0);
  assert.equal(await page.locator(':focus').getAttribute('id'), 'destination-trigger');

  await page.keyboard.press('Enter');
  assert.equal(await page.locator(':focus').getAttribute('id'), 'destination-editor');
});

test('controller replacement detaches old events and preserves both owners', async (t) => {
  const page = await load(t, { controlled: true });
  const trigger = page.locator('#source-trigger');
  await page.locator('#swap').click();
  await trigger.click();
  await page.keyboard.press('Enter');
  assert.equal(await trigger.textContent(), 'Mesa');

  await page.locator('#swap').click();
  assert.equal(await trigger.textContent(), 'Orbit');
  await page.locator('#mount').click();
  assert.equal(await trigger.count(), 0);
  await page.locator('#search').click();
  // WebKit does not focus buttons on pointer activation.
  await page.locator('#mount').focus();
  await page.keyboard.press('Enter');
  const editor = page.locator('#source-editor');
  assert.equal(await editor.inputValue(), 'or');
  assert.equal(await page.locator(':focus').getAttribute('id'), 'mount');

  await page.locator('#swap').click();
  await trigger.click();
  await page.locator('#previous').evaluate((button) => button.click());
  assert.equal(await page.locator(':focus').getAttribute('id'), 'source-editor');
  const first = page.getByRole('option', { name: 'Mesa' }).first();
  assert.equal(await editor.getAttribute('aria-activedescendant'), await first.getAttribute('id'));
  await page.keyboard.press('Escape');
  assert.equal(await trigger.textContent(), 'Mesa');
});

test('a filtered-out row cannot commit the option that moved into its slot', async (t) => {
  const page = await load(t);
  await page.locator('#source-trigger').click();
  const atlas = await page.getByRole('option', { name: 'Atlas' }).elementHandle();
  const editor = page.locator('#source-editor');
  await editor.fill('orb');
  await atlas.evaluate((row) => row.click());

  assert.equal(await page.locator(':focus').getAttribute('id'), 'source-editor');
  assert.equal(await editor.inputValue(), 'orb');

  // Clearing the filter makes Atlas eligible again, but its old row is retired.
  await editor.fill('');
  await atlas.evaluate((row) => row.click());
  assert.equal(await page.locator(':focus').getAttribute('id'), 'source-editor');
  await page.getByRole('option', { name: 'Orbit' }).click();
  assert.equal(await page.locator('#source-trigger').textContent(), 'Orbit');
});

test('reordering filtered choices keeps the active reference on Orbit', async (t) => {
  const page = await load(t, { controlled: true });
  await page.locator('#search').click();
  const editor = page.locator('#source-editor');
  const original = await editor.getAttribute('aria-activedescendant');
  await page.locator('#refresh').evaluate((button) => button.click());

  assert.equal(await editor.inputValue(), 'or');
  assert.equal(await page.locator(':focus').getAttribute('id'), 'source-editor');
  assert.equal(await editor.getAttribute('aria-activedescendant'), original);
  const east = page.getByRole('option', { name: 'Orbit East' });
  assert.equal(await east.getAttribute('id'), original);
  assert.equal(await east.getAttribute('aria-selected'), 'true');
  await editor.press('ArrowDown');
  const west = page.getByRole('option', { name: 'Orbit West' });
  assert.equal(await editor.getAttribute('aria-activedescendant'), await west.getAttribute('id'));
  await editor.press('Enter');
  assert.equal(await page.locator('#source-trigger').textContent(), 'Orbit West');
});

test('a batched removal and return rejects clicks before and after render', async (t) => {
  const page = await load(t, { controlled: true });
  await page.locator('#search').click();
  const original = await page.getByRole('option', { name: 'Orbit' }).elementHandle();
  const oldId = await original.getAttribute('id');
  await original.evaluate((row) => {
    document.querySelector('#recycle').click();
    row.click();
  });

  assert.equal(await page.locator(':focus').getAttribute('id'), 'source-editor');
  await original.evaluate((row) => row.click());
  assert.equal(await page.locator(':focus').getAttribute('id'), 'source-editor');
  const replacement = page.getByRole('option', { name: 'New Orbit' });
  assert.notEqual(await replacement.getAttribute('id'), oldId);
  assert.equal(await replacement.getAttribute('aria-selected'), 'false');
  await replacement.click();
  assert.equal(await page.locator('#source-trigger').textContent(), 'New Orbit');
});

test('switching open controllers retires the previous rows', async (t) => {
  const page = await load(t, { controlled: true });
  const trigger = page.locator('#source-trigger');
  const swap = () => page.locator('#swap').evaluate((button) => button.click());
  await trigger.click();
  await swap();
  await trigger.click();
  const mesa = await page.getByRole('option', { name: 'Mesa' }).first().elementHandle();
  const reference = await mesa.getAttribute('id');
  await swap();
  await mesa.evaluate((row) => row.click());

  assert.equal(await page.locator(':focus').getAttribute('id'), 'source-editor');
  const atlas = page.getByRole('option', { name: 'Atlas' });
  assert.notEqual(await atlas.getAttribute('id'), reference);
  await atlas.click();
  assert.equal(await trigger.textContent(), 'Atlas');
});

test('opaque IDs keep duplicate labels distinct through filtering and commitment', async (t) => {
  const page = await load(t, { controlled: true });
  const trigger = page.locator('#source-trigger');
  const editor = page.locator('#source-editor');
  const options = page.getByRole('listbox', { name: 'Source projects' });
  const rows = options.getByRole('option');

  await page.locator('#swap').click();
  await trigger.click();
  const ids = await rows.evaluateAll((nodes) => nodes.map((node) => node.id));
  assert.equal(ids.length, 3);
  assert.equal(new Set(ids).size, 3);
  for (const id of ids) assert.match(id, /^source-option-\d+$/);
  await rows.nth(1).click({ force: true });
  assert.equal(await editor.getAttribute('aria-activedescendant'), ids[0]);

  await editor.fill('Mesa');
  assert.equal(await rows.count(), 2);
  await editor.press('ArrowDown');
  const active = await editor.getAttribute('aria-activedescendant');
  assert.equal(active, ids[2]);
  assert.equal(await rows.last().getAttribute('id'), active);
  await editor.press('Enter');

  await trigger.click();
  assert.equal(await rows.last().getAttribute('aria-selected'), 'true');
  await rows.first().click();
  await trigger.click();
  assert.equal(await rows.first().getAttribute('aria-selected'), 'true');
  assert.equal(await rows.last().getAttribute('aria-selected'), 'false');
});

test('one live status follows available choices through filtering and language changes', async (t) => {
  const page = await load(t, { controlled: true, deferFocus: 'city' });
  const status = page.locator('#city-status');
  assert.equal(await status.count(), 1);
  assert.equal(await status.getAttribute('role'), 'status');
  assert.equal(await status.textContent(), '');
  const original = await status.elementHandle();

  await page.keyboard.press('Enter');
  const editor = page.locator('#city-editor');
  assert.equal(await status.textContent(), '2 villes disponibles');
  await editor.fill('ly');
  assert.equal(await editor.getAttribute('aria-activedescendant'), null);
  assert.equal(await status.textContent(), 'Toutes les villes proposées sont indisponibles');
  await page.locator('#language').evaluate((button) => button.click());
  assert.equal(await status.textContent(), 'All matching cities are unavailable');
  await editor.fill('l');
  assert.equal(await status.textContent(), '1 city available');
  await editor.fill('zz');
  assert.equal(await status.textContent(), 'No cities found');
  assert.ok((await status.boundingBox()).height > 1);
  assert.equal(await page.locator('#source-status').textContent(), '');
  assert.equal(await page.locator(':focus').getAttribute('id'), 'city-editor');

  await editor.press('Escape');
  assert.equal(await status.textContent(), '');
  assert.ok(await original.evaluate((node) => node.isConnected));
});

test('live results update after async refresh and stay quiet during navigation', async (t) => {
  const page = await load(t, { controlled: true });
  await page.locator('#search').click();
  const status = page.locator('#source-status');
  assert.equal(await status.count(), 1);
  assert.equal(await status.textContent(), '1 project available');
  await page.locator('#refresh').evaluate((button) => button.click());
  await page.getByRole('option', { name: 'Orbit West' }).waitFor();
  assert.equal(await status.textContent(), '2 projects available');
  await status.evaluate((node) => {
    const observer = new MutationObserver(() => {
      node.dataset.changed = 'true';
    });
    observer.observe(node, { childList: true, characterData: true, subtree: true });
  });

  await page.keyboard.press('ArrowDown');
  assert.equal(await status.getAttribute('data-changed'), null);
  await page.keyboard.press('Enter');
  assert.equal(await page.locator('#source-trigger').textContent(), 'Orbit West');
  assert.equal(await status.textContent(), '');
});

test('a localized city picker keeps its editor and choice when copy changes', async (t) => {
  const page = await load(t, { controlled: true, deferFocus: 'city' });
  const trigger = page.locator('#city-trigger');
  const language = page.locator('#language');
  const editor = page.locator('#city-editor');
  const toggleLanguage = () => language.evaluate((button) => button.click());

  assert.equal(await trigger.getAttribute('aria-label'), 'Ville de livraison, Choisir une ville');
  await page.keyboard.press('Enter');
  const original = await editor.elementHandle();
  assert.equal(await editor.getAttribute('aria-label'), 'Ville de livraison');
  assert.equal(await editor.getAttribute('placeholder'), 'Rechercher une ville');
  assert.equal(await editor.getAttribute('aria-controls'), 'city-options');
  const list = page.getByRole('listbox', { name: 'Villes proposées' });
  const unavailable = list.getByRole('option', { name: 'Lyon · Indisponible' });
  assert.equal(await unavailable.getAttribute('aria-disabled'), 'true');

  await editor.fill('absent');
  assert.equal(await page.locator('#city-status').textContent(), 'Aucune ville trouvée');
  await toggleLanguage();
  assert.equal(await page.locator('#city-status').textContent(), 'No cities found');
  assert.equal(await editor.inputValue(), 'absent');
  assert.ok(await original.evaluate((node) => node === document.activeElement));
  assert.equal(await editor.getAttribute('aria-label'), 'Delivery city');

  await editor.fill('l');
  assert.equal(await editor.getAttribute('aria-activedescendant'), 'city-option-2');
  await editor.press('Enter');
  assert.ok(await trigger.evaluate((node) => node === document.activeElement));
  assert.equal(await trigger.getAttribute('aria-label'), 'Delivery city, Lille');
  await toggleLanguage();
  assert.equal(await trigger.getAttribute('aria-label'), 'Ville de livraison, Lille');
  assert.equal(await trigger.textContent(), 'Lille');
});

test('the Jaspr editor leaves IME boundary keys to the browser', async (t) => {
  const page = await load(t);
  await page.locator('#source-trigger').click();
  await checkImeKeys(page.locator('#source-editor'));
});

test('page keys navigate results while the editor keeps focus', async (t) => {
  const page = await load(t);
  await checkPickerPaging(page, 'source', 'source-option-2');
});

test('reopening reveals the saved choice in the full list', async (t) => {
  await checkRestoredOption(await load(t), 'source');
});

async function compactProjects(t) {
  const page = await load(t, { controlled: true });
  await page.addStyleTag({
    content: '#source-options { height: 68px; overflow: auto; }',
  });
  return page;
}

test('a refreshed active option stays visible when its index changes', async (t) => {
  const page = await compactProjects(t);
  await page.locator('#source-trigger').click();
  const editor = page.locator('#source-editor');
  await editor.press('ArrowUp');
  const atlas = await editor.getAttribute('aria-activedescendant');
  await page.locator('#refresh').evaluate((button) => button.click());
  await page.getByRole('option', { name: 'Orbit West' }).waitFor();

  assert.equal(await editor.getAttribute('aria-activedescendant'), atlas);
  await assertActiveVisible(editor);
  await editor.fill('or');
  await assertActiveVisible(editor);
  await editor.press('Enter');
  assert.equal(await page.locator('#source-trigger').textContent(), 'Orbit East');
});

test('an open picker waits for editor focus before scrolling to the saved row', async (t) => {
  const page = await compactProjects(t);
  await page.evaluate(() => {
    document.querySelector('#source-trigger').click();
    document.querySelector('#city-trigger').focus();
  });
  const editor = page.locator('#source-editor');
  assert.equal(await page.locator('#source-options').evaluate((list) => list.scrollTop), 0);
  assert.equal(await page.locator(':focus').getAttribute('id'), 'city-trigger');

  await editor.focus();
  await assertActiveVisible(editor);
});

test('a focused editor reveals the active option of its replacement controller', async (t) => {
  const page = await compactProjects(t);
  const trigger = page.locator('#source-trigger');
  const swap = () => page.locator('#swap').evaluate((button) => button.click());
  await trigger.click();
  await swap();
  await trigger.click();
  const editor = page.locator('#source-editor');
  await assertActiveVisible(editor);
  await swap();

  await assertActiveVisible(editor);
  await editor.press('Enter');
  assert.equal(await trigger.textContent(), 'Orbit');
});

test('held Enter commits a project without reopening the Jaspr picker', async (t) => {
  const page = await load(t);
  const trigger = page.locator('#source-trigger');
  await trigger.click();
  await page.locator('#source-editor').fill('orb');
  await checkEnterReturnsToTrigger(page, 'source');
  assert.equal(await trigger.textContent(), 'Orbit');
});

test('opening and choosing a project leave submission to the host form', async (t) => {
  const page = await load(t);
  const trigger = page.locator('#source-trigger');
  const editor = page.locator('#source-editor');
  // Embed the hydrated field in a real form with its own submit button.
  await trigger.evaluate((button) => {
    const field = button.closest('.picker');
    const form = document.createElement('form');
    const submit = document.createElement('button');
    submit.type = 'submit';
    submit.textContent = 'Save project';
    form.addEventListener('submit', (event) => {
      event.preventDefault();
      form.dataset.submittedBy = event.submitter.textContent;
    });
    field.before(form);
    form.append(field, submit);
  });
  const submittedBy = () => page.locator('form').getAttribute('data-submitted-by');

  await trigger.click();
  assert.equal(await submittedBy(), null);
  await editor.fill('lum');
  await editor.press('Enter');
  assert.ok(await editor.isVisible());
  await editor.fill('orb');
  await editor.press('Enter');
  assert.equal(await trigger.textContent(), 'Orbit');
  await trigger.press('Space');
  await editor.press('Escape');
  assert.equal(await submittedBy(), null);

  await page.getByRole('button', { name: 'Save project' }).click();
  assert.equal(await submittedBy(), 'Save project');
});
