import {copyFrame, demoRoom, duration, height, silhouette, surface, transition, width} from './teleport.js';

const $ = (id) => document.getElementById(id);
const canvas = $('preview');
const ctx = canvas.getContext('2d', {alpha: false});
const input = $('input');
const camera = $('camera');
const liveCanvas = surface();
const live = liveCanvas.getContext('2d', {willReadFrequently: true});
const demoID = 'vanish-demo';
const setup = await window.vanish.setup();
let stream, room, animation, captureAt, lastVideoTime, demoFrame;
let startPending = false;
let hidden = false;
let fresh = false;
let previousOut;
let frameDirty = true;
let sending = false;
let copyTimer;

function refreshControls() {
  const active = Boolean(stream || demoFrame);
  const ready = Boolean(demoFrame || (stream && fresh));
  const mode = animation ? 'effect' : hidden ? 'hidden' : demoFrame ? 'demo' : ready ? 'live' : 'standby';
  $('state').dataset.mode = mode;
  $('state').textContent = ({
    effect: 'Teleporting', hidden: 'Vanished', demo: 'Demo', live: 'Live', standby: 'Standby',
  })[mode];
  $('source-type').textContent = demoFrame ? 'Demo room' : 'Virtual camera output';
  $('standby').hidden = ready;
  $('start').textContent = active ? 'Stop camera' : 'Start camera';
  $('start').disabled = startPending;
  $('demo').disabled = startPending || active;
  $('refresh').disabled = startPending || active;
  camera.disabled = startPending || active;
  $('capture').disabled = !ready || hidden || Boolean(animation || captureAt);
  $('capture').textContent = captureAt ? 'Capturing room…' : room ? 'Retake empty room' : 'Capture empty room';
  $('toggle').disabled = !room || Boolean(animation || captureAt);
  $('toggle').textContent = hidden ? '↶ Reappear' : 'ϟ Vanish';
  $('instructions').textContent = room
    ? 'Empty room saved. Use the Vanish button or your shortcut.'
    : demoFrame ? 'Capture the demo room to try the effect.'
      : 'Capture your empty room first. You’ll have four seconds to step aside.';
}

async function refreshCameras() {
  const selection = camera.value;
  let devices = [];
  try {
    devices = (await navigator.mediaDevices.enumerateDevices()).filter((device) =>
      device.kind === 'videoinput' && device.deviceId &&
      !/OBS Virtual Camera|OBS-Camera|Vanish Cam/i.test(device.label));
  } catch {
    // The default webcam request can show the system permission prompt.
  }
  camera.replaceChildren(new Option('Default webcam', ''));
  for (const [index, device] of devices.entries()) {
    camera.add(new Option(device.label || `Camera ${index + 1}`, device.deviceId));
  }
  camera.add(new Option('Demo room', demoID));
  if ([...camera.options].some((option) => option.value === selection)) camera.value = selection;
}

function report(error) {
  $('camera-error').hidden = !error;
  $('camera-error').textContent = error ?? '';
}

function stop() {
  const previous = stream;
  stream = undefined;
  previous?.getTracks().forEach((track) => track.stop());
  input.srcObject = null;
  demoFrame = room = animation = captureAt = lastVideoTime = undefined;
  fresh = hidden = false;
  $('countdown').hidden = true;
  refreshControls();
}

async function start(selection) {
  if (startPending || stream || demoFrame) return;
  report();
  if (selection === demoID) {
    camera.value = demoID;
    demoFrame = demoRoom(true);
    live.drawImage(demoFrame, 0, 0);
    refreshControls();
    return;
  }

  startPending = true;
  refreshControls();
  try {
    if (!await window.vanish.allowCamera()) {
      throw new DOMException('Camera access denied.', 'NotAllowedError');
    }
    stream = await navigator.mediaDevices.getUserMedia({
      audio: false,
      video: {
        ...(selection ? {deviceId: {exact: selection}} : {}),
        width: {ideal: 1280}, height: {ideal: 720}, frameRate: {ideal: 30},
      },
    });
    const track = stream.getVideoTracks()[0];
    if (/OBS Virtual Camera|OBS-Camera|Vanish Cam/i.test(track.label)) {
      throw new Error('Select a physical webcam from the camera list.');
    }
    track.addEventListener('ended', () => {
      stop();
      report('The camera disconnected. Reconnect it and try again.');
    }, {once: true});
    input.srcObject = stream;
    await input.play();
    await refreshCameras();
    const id = track.getSettings().deviceId;
    if ([...camera.options].some((option) => option.value === id)) camera.value = id;
  } catch (error) {
    stop();
    report(error.name === 'NotAllowedError'
      ? 'Allow camera access in your system settings, then try again.'
      : error.name === 'NotReadableError' ? 'The camera is busy or unavailable. Close other camera apps and try again.'
        : error.message);
  } finally {
    startPending = false;
    refreshControls();
  }
}

function paintInput() {
  if (!stream || input.readyState < 2 || input.currentTime === lastVideoTime) return false;
  lastVideoTime = input.currentTime;
  const scale = Math.max(width / input.videoWidth, height / input.videoHeight);
  const w = input.videoWidth * scale, h = input.videoHeight * scale;
  live.drawImage(input, (width - w) / 2, (height - h) / 2, w, h);
  if (!fresh) {
    fresh = true;
    refreshControls();
  }
  return true;
}

function standby() {
  ctx.fillStyle = '#101018';
  ctx.fillRect(0, 0, width, height);
  ctx.font = '20px monospace';
  ctx.fillStyle = '#bdb4cf';
  ctx.textAlign = 'center';
  ctx.fillText('VANISH CAM  /  CAMERA OFF', width / 2, height / 2 + 7);
}

function send() {
  if (!frameDirty || sending || !setup.url) return;
  frameDirty = false;
  sending = true;
  canvas.toBlob(async (jpeg) => {
    try {
      if (jpeg) await window.vanish.sendFrame(new Uint8Array(await jpeg.arrayBuffer()));
    } finally {
      sending = false;
    }
  }, 'image/jpeg', .83);
}

function render() {
  const updated = paintInput();
  const now = performance.now();
  if (captureAt) {
    const left = Math.ceil((captureAt - now) / 1000);
    if (left > 0) {
      $('count').textContent = left;
    } else {
      room = copyFrame(liveCanvas);
      captureAt = undefined;
      $('countdown').hidden = true;
      refreshControls();
    }
  }
  if (animation) {
    const progress = (now - animation.start) / duration;
    if (progress < 1) {
      transition(ctx, animation.foreground, room, animation.subject, hidden ? 1 - progress : progress);
      previousOut = null;
      frameDirty = true;
      send();
      return;
    }
    hidden = !hidden;
    animation = undefined;
    refreshControls();
  }
  const out = hidden ? room : demoFrame || (fresh ? liveCanvas : undefined);
  if (out !== previousOut || (out === liveCanvas && updated)) {
    if (out) ctx.drawImage(out, 0, 0);
    else standby();
    previousOut = out;
    frameDirty = true;
  }
  send();
}

function toggle() {
  if (!room || animation || captureAt) return;
  const foreground = copyFrame(liveCanvas);
  const subject = silhouette(foreground, room);
  animation = {foreground, subject, start: performance.now()};
  refreshControls();
}

$('start').addEventListener('click', () => stream || demoFrame ? stop() : start(camera.value));
$('demo').addEventListener('click', () => start(demoID));
$('refresh').addEventListener('click', refreshCameras);
$('capture').addEventListener('click', () => {
  if (demoFrame) room = copyFrame(demoRoom(false));
  else {
    captureAt = performance.now() + 4000;
    $('count').textContent = '4';
    $('countdown').hidden = false;
  }
  refreshControls();
});
$('toggle').addEventListener('click', toggle);
const shortcutDialog = $('shortcut-dialog');
const shortcutKey = $('shortcut-key');
const shortcutModifiers = ['control', 'alt', 'shift', 'command'];
let shortcut = setup.shortcut;

for (const key of [...'ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789', ...Array.from({length: 12}, (_, i) => `F${i + 1}`)]) {
  shortcutKey.add(new Option(key, key));
}
$('command-option').hidden = setup.platform !== 'darwin';
if (setup.platform === 'darwin') $('alt-label').textContent = 'Option';

function showShortcut() {
  const {selection, available} = shortcut;
  const labels = ['Ctrl', setup.platform === 'darwin' ? 'Option' : 'Alt', 'Shift', 'Command'];
  $('shortcut-label').textContent = available ? 'Global shortcut' : 'Shortcut in app';
  const title = labels.filter((_, i) => selection[shortcutModifiers[i]]).concat(selection.key).join(' + ');
  $('shortcut-value').textContent = title;
  $('edit-shortcut').setAttribute('aria-label', `Change vanish shortcut. Current shortcut: ${title}`);
}

function editShortcut(value) {
  shortcutKey.value = value.key;
  for (const id of shortcutModifiers) $(`shortcut-${id}`).checked = value[id];
  $('shortcut-error').hidden = true;
}

$('edit-shortcut').addEventListener('click', () => {
  editShortcut(shortcut.selection);
  shortcutDialog.showModal();
});
$('reset-shortcut').addEventListener('click', () => {
  editShortcut({key: 'V', control: true, shift: true, alt: false, command: false});
});
$('cancel-shortcut').addEventListener('click', () => shortcutDialog.close());
$('shortcut-form').addEventListener('submit', async (event) => {
  event.preventDefault();
  const candidate = {key: shortcutKey.value};
  for (const id of shortcutModifiers) candidate[id] = $(`shortcut-${id}`).checked;
  const save = $('save-shortcut');
  if (save.disabled) return;
  save.disabled = true;
  let result;
  try {
    result = await window.vanish.saveShortcut(candidate);
  } catch {
    result = {error: 'Could not save the shortcut.'};
  } finally {
    save.disabled = false;
  }
  if (result.error) {
    $('shortcut-error').textContent = result.error;
    $('shortcut-error').hidden = false;
    return;
  }
  shortcut = result;
  showShortcut();
  shortcutDialog.close();
});

function shortcutPressed() {
  if (!shortcutDialog.open && !$('setup').open) toggle();
}

window.vanish.onToggle(shortcutPressed);
window.addEventListener('keydown', (event) => {
  const {selection, available} = shortcut;
  if (available || event.repeat || shortcutDialog.open || $('setup').open) return;
  const key = event.code.replace(/^(Key|Digit)/, '');
  if (key !== selection.key || event.ctrlKey !== selection.control || event.altKey !== selection.alt ||
      event.shiftKey !== selection.shift || event.metaKey !== selection.command) return;
  event.preventDefault();
  shortcutPressed();
});
showShortcut();
$('guide').addEventListener('click', () => $('setup').showModal());
$('download').addEventListener('click', () => window.vanish.openOBS());
$('copy').addEventListener('click', async () => {
  await window.vanish.copyFeed();
  $('copy').textContent = 'Copied';
  clearTimeout(copyTimer);
  copyTimer = setTimeout(() => { $('copy').textContent = 'Copy OBS feed URL'; }, 2000);
});
if (setup.platform === 'darwin') {
  $('obs-start').textContent = 'Click Start Virtual Camera in OBS and approve the camera extension if macOS prompts you.';
}
$('address').textContent = setup.url || 'Local feed unavailable';
$('feed-status').textContent = setup.url ? 'Feed ready' : setup.error;
$('feed-status').toggleAttribute('data-ready', Boolean(setup.url));
$('copy').disabled = !setup.url;
standby();
refreshControls();
setInterval(render, 33);
await refreshCameras();
if (setup.demo) start(demoID);
