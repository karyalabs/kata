import assert from 'node:assert/strict';

// Exercise Chromium's editor pipeline. The final input event can still have
// isComposing set, with only compositionend marking the committed value.
export async function checkComposition(page, trigger, editor, prefix) {
  const session = await page.context().newCDPSession(page);
  const compose = (text) => session.send('Input.imeSetComposition', {
    text,
    selectionStart: text.length,
    selectionEnd: text.length,
  });
  const active = () => editor.getAttribute('aria-activedescendant');

  await trigger.click();
  await compose('orb');
  assert.equal(await editor.inputValue(), 'orb');
  assert.equal(await active(), prefix + 'atlas');

  await compose('');
  assert.equal(await editor.inputValue(), '');
  assert.equal(await active(), prefix + 'atlas');

  await compose('orb');
  await session.send('Input.insertText', { text: 'orb' });
  assert.equal(await editor.inputValue(), 'orb');
  assert.equal(await active(), prefix + 'orbit');
  await page.keyboard.press('Enter');
  assert.equal(await trigger.textContent(), 'Orbit');
  assert.ok(await trigger.evaluate((node) => node === document.activeElement));
}
