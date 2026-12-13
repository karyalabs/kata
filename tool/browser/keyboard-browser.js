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
