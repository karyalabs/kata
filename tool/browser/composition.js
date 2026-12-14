import assert from 'node:assert/strict';

// Exercise Chromium's editor pipeline. The final input event can still have
// isComposing set, with only compositionend marking the committed value.
export async function checkComposition(page, trigger, editor, { initial, match }) {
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
  assert.equal(await active(), initial);

  await compose('');
  assert.equal(await editor.inputValue(), '');
  assert.equal(await active(), initial);

  await compose('orb');
  await session.send('Input.insertText', { text: 'orb' });
  assert.equal(await editor.inputValue(), 'orb');
  assert.equal(await active(), match);
  await page.keyboard.press('Enter');
  assert.equal(await trigger.textContent(), 'Orbit');
  assert.ok(await trigger.evaluate((node) => node === document.activeElement));
}

// At a composition boundary the browser can report only the legacy IME
// key code. Some engines ignore keyCode in the KeyboardEvent constructor.
export async function checkImeKeys(control) {
  await control.focus();
  const active = () => control.getAttribute('aria-activedescendant');
  const initial = await active();
  assert.ok(initial);
  for (const key of ['ArrowDown', 'PageDown', 'PageUp', 'Enter', 'Escape']) {
    const unhandled = await control.evaluate((node, key) => {
      const event = new KeyboardEvent('keydown', {
        key, bubbles: true, cancelable: true, isComposing: false,
      });
      Object.defineProperty(event, 'keyCode', { value: 229 });
      return node.dispatchEvent(event);
    }, key);
    assert.ok(unhandled, key);
    assert.equal(await active(), initial);
    assert.ok(await control.evaluate((node) => document.activeElement === node));
  }

  await control.press('ArrowDown');
  assert.notEqual(await active(), initial);
}
