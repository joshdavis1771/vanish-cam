const fs = require('node:fs');
const path = require('node:path');

const defaults = {key: 'V', control: true, shift: true, alt: false, command: false};
const modifiers = [
  ['control', 'Control'],
  ['alt', 'Alt'],
  ['shift', 'Shift'],
  ['command', 'Command'],
];

function normalize(value, platform) {
  if (!value || typeof value.key !== 'string' || !/^(?:[A-Z0-9]|F(?:[1-9]|1[0-2]))$/.test(value.key)) return;
  const result = {key: value.key};
  for (const [id] of modifiers) {
    if (typeof value[id] !== 'boolean') return;
    result[id] = value[id] && (id !== 'command' || platform === 'darwin');
  }
  if (result.control || result.alt || result.command || result.key.length > 1) return result;
}

function createShortcut({globalShortcut, platform, directory, action}) {
  const file = path.join(directory, 'shortcut.json');
  let selection = defaults;
  let active;

  function register(accelerator) {
    try {
      return globalShortcut.register(accelerator, action);
    } catch {
      return false;
    }
  }

  function combo(value) {
    return modifiers.filter(([id]) => value[id]).map(([, name]) => name).concat(value.key).join('+');
  }

  function state() {
    return {selection, available: Boolean(active)};
  }

  try {
    selection = normalize(JSON.parse(fs.readFileSync(file, 'utf8')), platform) ?? defaults;
  } catch {
    // First launch or an unreadable preference uses the default shortcut.
  }
  const initial = combo(selection);
  if (register(initial)) active = initial;

  function save(request) {
    const candidate = normalize(request, platform);
    if (!candidate) {
      const keys = platform === 'darwin' ? 'Control, Option, or Command' : 'Ctrl or Alt';
      return {error: `Choose ${keys} with a letter or number, or choose an F-key.`};
    }
    const accelerator = combo(candidate);
    const changed = accelerator !== active;
    if (changed && !register(accelerator)) {
      return {error: 'That shortcut is unavailable. Choose another combination.'};
    }

    try {
      fs.mkdirSync(directory, {recursive: true});
      fs.writeFileSync(file + '.tmp', JSON.stringify(candidate));
      fs.renameSync(file + '.tmp', file);
    } catch {
      if (changed) globalShortcut.unregister(accelerator);
      return {error: 'Could not save the shortcut. Your previous setting is still selected.'};
    }

    if (active && changed) globalShortcut.unregister(active);
    active = accelerator;
    selection = candidate;
    return state();
  }

  return {state, save};
}

module.exports = {createShortcut};
