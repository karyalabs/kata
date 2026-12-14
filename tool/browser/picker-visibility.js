import assert from 'node:assert/strict';

export async function assertActiveVisible(editor) {
  const reference = await editor.getAttribute('aria-activedescendant');
  assert.ok(reference);
  assert.ok(await editor.evaluate((node) => node === document.activeElement));
  const option = editor.page().locator(`#${reference}`);
  assert.ok(await option.evaluate((row) => {
    const bounds = row.getBoundingClientRect();
    const list = row.parentElement.getBoundingClientRect();
    // Scroll offsets can round to the nearest CSS pixel.
    return bounds.top >= list.top - 1 && bounds.bottom <= list.bottom + 1;
  }), `Expected ${reference} inside the listbox`);
}

export async function checkRestoredOption(page, id) {
  await page.addStyleTag({
    content: `#${id}-options { height: 68px; overflow: auto; }`,
  });
  const trigger = page.locator(`#${id}-trigger`);
  const editor = page.locator(`[aria-controls="${id}-options"][role=combobox]`);
  await trigger.click();
  await editor.fill('orb');
  await editor.press('Enter');
  assert.equal(await trigger.textContent(), 'Orbit');

  // Reopen with the full collection, where Orbit no longer fits at the top.
  await trigger.click();
  assert.equal(await editor.inputValue(), '');
  await assertActiveVisible(editor);
  await editor.press('Escape');
  assert.ok(await trigger.evaluate((node) => node === document.activeElement));
}
