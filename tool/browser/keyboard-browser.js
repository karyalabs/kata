import assert from 'node:assert/strict';
import { chromium, firefox, webkit } from 'playwright-core';

// WebKit can skip links during Tab traversal. Probe an unrelated page once
// so a regression in the lab cannot change the expected destination.
async function tabVisitsLinks(browser) {
  const page = await browser.newPage();
  try {
    await page.setContent(
      '<button>Start</button><a href="#end">Link</a><button>End</button>',
    );
    await page.getByText('Start').focus();
    await page.keyboard.press('Tab');
    const destination = await page.evaluate(
      () => document.activeElement.textContent,
    );
    assert.ok(['Link', 'End'].includes(destination), 'Unexpected Tab destination');
    return destination === 'Link';
  } finally {
    await page.close();
  }
}

export async function launchKeyboardBrowser() {
  const engine = process.env.KATA_BROWSER ?? 'chrome';
  switch (engine) {
    case 'chrome': {
      const browser = await chromium.launch({ channel: 'chrome', chromiumSandbox: true });
      return { browser, visitsLinks: true };
    }
    case 'firefox':
      return { browser: await firefox.launch(), visitsLinks: true };
    case 'webkit': {
      const browser = await webkit.launch();
      try {
        return { browser, visitsLinks: await tabVisitsLinks(browser) };
      } catch (error) {
        await browser.close();
        throw error;
      }
    }
    default:
      throw new Error(`Unsupported KATA_BROWSER: ${engine}`);
  }
}

// Playwright's desktop keyboard map has no remote Select key. Dispatch it
// to the actual focused control and let the binding handle the event.
export async function pressPickerKey(page, key) {
  if (key !== 'Select') {
    await page.keyboard.press(key);
    return;
  }
  const focused = page.locator(':focus');
  const event = { key, bubbles: true, cancelable: true };
  await focused.dispatchEvent('keydown', event);
  // A held key can repeat on the editor or trigger that just gained focus.
  await focused.dispatchEvent('keydown', { ...event, repeat: true });
  await focused.dispatchEvent('keyup', event);
}

// Playwright sends a real auto-repeat when the key is already down. A button
// can synthesize a click on each keydown, including after focus returns to it.
export async function checkEnterReturnsToTrigger(page, id) {
  const trigger = page.locator(`#${id}-trigger`);
  const editor = page.locator(`[aria-controls="${id}-options"][role=combobox]`);
  const focused = (control) => control.evaluate((node) => node === document.activeElement);

  await page.keyboard.down('Enter');
  assert.ok(await focused(trigger));
  await page.keyboard.down('Enter');
  await page.keyboard.up('Enter');
  assert.ok(await focused(trigger), 'Held Enter reopened the picker');
  assert.equal(await editor.isVisible(), false);

  // A fresh press must still open the picker, without committing on repeat.
  await page.keyboard.down('Enter');
  assert.ok(await focused(editor));
  await page.keyboard.down('Enter');
  await page.keyboard.up('Enter');
  assert.ok(await focused(editor));
  await page.keyboard.press('Escape');
}
