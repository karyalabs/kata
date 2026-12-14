import assert from 'node:assert/strict';

export async function checkPickerPaging(page, id, destination) {
  const trigger = page.locator(`#${id}-trigger`);
  await trigger.click();
  const options = page.locator(`#${id}-options`);
  const editor = page.locator(`[aria-controls="${id}-options"][role=combobox]`);
  const active = () => editor.getAttribute('aria-activedescendant');
  const initial = await active();
  assert.ok(initial);

  // Fit two whole options, leaving a partially visible third.
  await options.evaluate((list) => {
    const height = list.querySelector('.active').getBoundingClientRect().height;
    list.style.height = `${height * 2.25}px`;
    list.style.overflow = 'auto';
    list.style.padding = '0';
    list.style.maxHeight = 'none';
  });
  await editor.press('Shift+PageDown');
  assert.equal(await active(), initial);
  await editor.press('PageDown');
  assert.equal(await active(), destination);
  assert.equal(await editor.inputValue(), '');
  assert.ok(await editor.evaluate((node) => node === document.activeElement));
  assert.equal(await options.locator('[aria-selected=true]').count(), 0);
  assert.ok(await options.evaluate((list) => {
    const row = list.querySelector('.active').getBoundingClientRect();
    const bounds = list.getBoundingClientRect();
    return row.top >= bounds.top && row.bottom <= bounds.bottom;
  }));

  // A larger page clamps to the first enabled option.
  await options.evaluate((list) => { list.style.height = '300px'; });
  await editor.press('PageUp');
  assert.equal(await active(), initial);
  await editor.fill('lum');
  await editor.press('PageDown');
  assert.equal(await active(), null);
  assert.equal(await editor.inputValue(), 'lum');
  await editor.fill('orb');
  await editor.press('PageDown');
  assert.equal(await editor.inputValue(), 'orb');
  await editor.press('Enter');
  assert.equal(await trigger.textContent(), 'Orbit');
}
