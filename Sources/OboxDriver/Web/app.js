'use strict';

// Pairing codes belong in the form, never in a shared link.
function cleanAddress() {
  if (location.hash || location.search) history.replaceState(null, '', location.pathname);
}
cleanAddress();
window.addEventListener('hashchange', cleanAddress);

const $ = id => document.getElementById(id);
const names = { codex: 'Codex', claude: 'Claude Code' };
let state, busy = false, offline = false, manual = false;
let closedOffline = false, pairing = false;
let stateVersion = 0, frameVersion = 0, inputVersion = 0;
let stateTimer, frameTimer, noticeTimer;
let previousMessages = '';
const frame = $('frame');

function notify(text, duration = 5500) {
  clearTimeout(noticeTimer);
  $('notice-text').textContent = text;
  $('notice').hidden = !text;
  if (text) noticeTimer = setTimeout(() => notify(''), duration);
}
$('dismiss').onclick = () => notify('');

async function request(path, body, timeout = 8000) {
  const options = {
    credentials: 'same-origin', mode: 'same-origin', redirect: 'error',
    cache: 'no-store', headers: { 'X-Obox': '1' }, signal: AbortSignal.timeout(timeout)
  };
  if (body) {
    options.method = 'POST';
    options.headers['Content-Type'] = 'application/json';
    options.body = JSON.stringify(body);
  }
  let res;
  try {
    res = await fetch('api/' + path, options);
  } catch {
    if (path === 'approval') throw new Error('Pairing interrupted. Check the Mac and start sharing again.');
    throw new Error('Could not reach Open Box Driver. Check your network and try again.');
  }
  if (!res.ok) {
    const data = await res.json().catch(() => ({}));
    throw Object.assign(new Error(data.error || 'Request failed (' + res.status + ').'), { status: res.status });
  }
  if (path === 'frame') return { blob: await res.blob(), pointer: res.headers.get('X-Obox-Pointer') };
  return res.status === 204 ? {} : res.json();
}

function ask(title, text, action, onConfirm) {
  const dialog = $('confirm');
  $('confirm-title').textContent = title;
  $('confirm-text').textContent = text;
  $('proceed').textContent = action;
  $('proceed').onclick = () => { dialog.close(); onConfirm(); };
  $('cancel').onclick = () => dialog.close();
  dialog.showModal();
}

// A single input keeps paste, native one-time codes and screen readers working.
const code = $('code');
const slots = $('digits').querySelectorAll('span');
function drawCode() {
  const digits = code.value.replace(/\D/g, '').slice(0, 6);
  if (digits !== code.value) code.value = digits;
  slots.forEach((slot, i) => {
    slot.textContent = digits[i] || '';
    slot.classList.toggle('active', i === Math.min(5, code.selectionStart));
  });
}
code.oninput = () => { drawCode(); $('pair-error').hidden = true; };
code.onkeyup = code.onfocus = drawCode;
code.onclick = event => {
  const index = [...slots].findIndex(slot => event.clientX < slot.getBoundingClientRect().right);
  const start = index < 0 ? 6 : index;
  code.setSelectionRange(start, start + 1);
  drawCode();
};

function pairError(text) {
  $('pair-error').textContent = text;
  $('pair-error').hidden = !text;
}

// Restore the view only from a fresh, authenticated state response.
function concealSession() {
  stopFrames();
  $('confirm').close();
  $('conversation').hidden = true;
  $('transcript').replaceChildren();
  $('queue').replaceChildren();
  $('host').textContent = $('host').title = $('agent').title = '';
  $('type-text').value = '';
  previousMessages = '';
  if (state) { state.messages = []; state.queued = []; }
  notify('');
}

function reset(reason) {
  stateVersion++;
  clearTimeout(stateTimer);
  concealSession();
  expand(false);
  state = null;
  offline = false;
  $('workspace').classList.remove('offline');
  $('workspace').hidden = true;
  $('pairing').hidden = false;
  $('prompt').value = code.value = '';
  $('agent').replaceChildren();
  delete $('agent').dataset.options;
  drawCode();
  pairError(reason);
}

function disconnectOffline() {
  closedOffline = true;
  reset('Connection lost. Stop sharing on the Mac to revoke browser access.');
}

// Keep the request token in this call only. Run one poll at a time so cancellation
// can revoke a session even if the Mac approved it during the last request.
async function awaitApproval({ approval, request: token }) {
  if (typeof approval !== 'string' || !/^\d{4}$/.test(approval) || typeof token !== 'string' || !/^[a-f0-9]{64}$/i.test(token)) {
    throw new Error('Invalid approval request. Get a new code on the Mac.');
  }
  const cancel = $('cancel-approval');
  const expires = Date.now() + 60000;
  let cancelled = false, wake, timer;
  $('pair-form').hidden = true;
  $('approval-code').textContent = approval;
  $('approval-code').setAttribute('aria-label', approval.split('').join(' '));
  $('approval').hidden = false;
  $('approval-title').focus();
  cancel.onclick = () => {
    cancelled = cancel.disabled = true;
    cancel.textContent = 'Cancelling…';
    if (wake) wake();
  };
  try {
    while (Date.now() < expires) {
      await new Promise(resolve => {
        wake = resolve;
        timer = setTimeout(resolve, Math.min(1100, expires - Date.now()));
      });
      clearTimeout(timer);
      wake = null;
      if (cancelled) {
        await request('approval', { request: token, cancel: true });
        pairError('Cancelled. Start sharing again on the Mac to reconnect.');
        return false;
      }
      const remaining = expires - Date.now();
      if (remaining <= 0) break;
      const result = await request('approval', { request: token }, Math.min(8000, remaining));
      if (cancelled) {
        if (result.approval) await request('approval', { request: token, cancel: true });
        else await request('logout', {});
        return false;
      }
      if (!result.approval) return true;
      if (result.approval !== approval) throw new Error('The digits changed. Get a new code on the Mac.');
    }
    throw new Error('Approval timed out. Get a new code on the Mac.');
  } finally {
    clearTimeout(timer);
    cancel.onclick = null;
    cancel.disabled = false;
    cancel.textContent = 'Cancel';
    $('approval').hidden = true;
    $('approval-code').textContent = '';
    $('approval-code').removeAttribute('aria-label');
    $('pair-form').hidden = false;
  }
}

async function pair() {
  if (busy || document.hidden) return;
  if (code.value.length !== 6) {
    pairError('Enter all six digits from Open Box Driver.');
    code.focus();
    return;
  }
  closedOffline = false;
  clearTimeout(stateTimer);
  stateVersion++;
  pairing = busy = code.disabled = $('pair-button').disabled = true;
  $('pair-label').textContent = 'Connecting…';
  pairError('');
  try {
    const result = await request('pair', { code: code.value });
    code.value = '';
    drawCode();
    if (!(await awaitApproval(result))) return;
    pairing = false;
    await refresh();
  } catch (error) {
    pairError(error.message);
  } finally {
    pairing = busy = code.disabled = $('pair-button').disabled = false;
    $('pair-label').textContent = 'Connect';
    if (state) updateActions();
    else if (!document.hidden) code.select();
  }
}
$('pair-form').onsubmit = event => { event.preventDefault(); pair(); };

async function refresh() {
  if (document.hidden || closedOffline || pairing) return;
  clearTimeout(stateTimer);
  const version = ++stateVersion;
  try {
    const next = await request('state');
    if (version !== stateVersion) return;
    const entered = !state;
    if (offline) notify('');
    offline = false;
    state = next;
    $('workspace').classList.remove('offline');
    $('pairing').hidden = true;
    $('workspace').hidden = false;
    $('host').textContent = $('host').title = state.host;
    $('workspace').classList.toggle('desktop-only', !!state.desktopOnly);
    $('conversation').hidden = !!state.desktopOnly;
    if (!state.desktopOnly) renderConversation();
    updateActions();
    if (state.screen && !frameTimer && !document.hidden) nextFrame();
    if (!state.screen) {
      expand(false);
      stopFrames();
      showScreenNote('Screen paused', 'Check screen access on your Mac. After unlocking, pair again.');
    }
    if (entered && !state.desktopOnly && !matchMedia('(pointer: coarse)').matches) $('prompt').focus();
  } catch (error) {
    if (version !== stateVersion) return;
    if (error.status === 401) {
      if (state) reset('Session ended. Pair again to reconnect.');
      else if (busy) pairError('Allow cookies in this browser, then request a new code.');
      return;
    }
    if (!state) return pairError(error.message);
    offline = true;
    concealSession();
    expand(false);
    $('workspace').hidden = false;
    $('workspace').classList.add('offline');
    $('host').textContent = 'Reconnecting…';
    showScreenNote('Connection lost', 'Trying to reconnect to the Mac…');
    updateActions();
  }
  if (version === stateVersion && !document.hidden) stateTimer = setTimeout(refresh, 1250);
}

// Reject stale reads and avoid replaying actions after a lost connection.
async function action(name, data = {}) {
  if (!state || busy || offline || document.hidden) return false;
  busy = true;
  stateVersion++;
  clearTimeout(stateTimer);
  updateActions();
  let done = false;
  try {
    await request(name, data);
    done = true;
    if (name === 'logout') reset('');
  } catch (error) {
    if (error.status === 401) reset('Session ended. Pair again to reconnect.');
    else if (name === 'logout') disconnectOffline();
    else notify(error.message);
  } finally {
    if (state) await refresh();
    busy = false;
    if (state) updateActions();
  }
  return done;
}

// Never parse agent output as HTML. Show the destination of each external link.
function appendReply(content, text) {
  let offset = 0;
  for (const match of text.matchAll(/\[([^\]\n]{1,200})\]\((https:\/\/[^\s()]{1,2048})\)/gi)) {
    let url;
    try { url = new URL(match[2]); } catch { continue; }
    if (url.protocol !== 'https:' || url.username || url.password) continue;
    const link = document.createElement('a');
    link.href = url.href;
    link.target = '_blank';
    link.rel = 'noopener noreferrer';
    link.textContent = match[1] + ' (' + url.host + ')';
    content.append(text.slice(offset, match.index), link);
    offset = match.index + match[0].length;
  }
  content.append(text.slice(offset));
}

function queuedItem(message, index) {
  const item = document.createElement('li');
  const content = document.createElement('bdi');
  content.textContent = message.text;
  const remove = document.createElement('button');
  remove.type = 'button';
  remove.className = 'icon-button';
  remove.setAttribute('aria-label', 'Remove queued message ' + (index + 1));
  remove.title = 'Remove from queue';
  remove.append($('dismiss').querySelector('svg').cloneNode(true));
  remove.onclick = () => action('unqueue', { id: message.id });
  item.append(content, remove);
  return item;
}

function renderConversation() {
  const agent = $('agent');
  const model = state.localModel || '';
  names.codex = model ? 'Codex · Ollama' : 'Codex';
  const available = state.agents.filter(id => model ? id === 'codex' : Object.hasOwn(names, id));
  if (agent.dataset.options !== available.join() || agent.title !== model) {
    agent.title = model;
    const old = agent.value;
    agent.replaceChildren(...available.map(id => new Option(names[id], id)));
    const preferred = state.defaultAgent || 'codex';
    if (available.includes(old)) agent.value = old;
    else if (!old && available.includes(preferred)) agent.value = preferred;
    else if (available.length) {
      // Never switch providers without an explicit choice.
      const choose = new Option('Choose agent', '', false, true);
      choose.disabled = true;
      agent.prepend(choose);
      agent.value = '';
    }
    agent.dataset.options = available.join();
  }
  $('empty-title').textContent = available.length ? 'What can Obox do for you?' : 'Set up chat on your Mac';
  $('empty-caption').hidden = !!available.length;
  $('example').hidden = !available.length;
  $('model').hidden = agent.options.length < 2;
  $('composer').hidden = !available.length && !state.running;
  $('working').hidden = !state.running;
  $('empty').hidden = state.messages.length > 0 || state.running;
  const queued = state.queued || [];
  const snapshot = JSON.stringify([model, state.messages, queued]);
  if (snapshot === previousMessages) return;
  const stream = $('messages');
  const atEnd = stream.scrollHeight - stream.scrollTop - stream.clientHeight < 70;
  const items = state.messages.map(message => {
    const item = document.createElement('div');
    item.className = 'message ' + message.role;
    if (message.role !== 'user') {
      const author = document.createElement('strong');
      author.textContent = message.role === 'error' ? 'Task error' : 'Obox';
      item.append(author);
    }
    // Keep even HTML-like replies and bidirectional text isolated from the sender label.
    const content = document.createElement('bdi');
    if (message.role === 'assistant') appendReply(content, message.text);
    else content.textContent = message.text;
    item.append(content);
    return item;
  });
  $('transcript').replaceChildren(...items);
  $('progress').textContent = queued.length ? 'Obox is working · ' + queued.length + ' queued' : 'Obox is working…';
  $('queue').hidden = !queued.length;
  $('queue').replaceChildren(...queued.map(queuedItem));
  if (atEnd || !previousMessages || state.messages.at(-1)?.role === 'user') stream.scrollTop = stream.scrollHeight;
  previousMessages = snapshot;
}

function updateActions() {
  if (!state) return;
  if (manual && (state.running || !state.control || offline)) setManual(false);
  const blocked = busy || offline;
  $('disconnect').disabled = busy;
  $('agent').disabled = blocked || state.running;
  $('prompt').disabled = !state.screen || state.desktopOnly || offline || manual || !$('agent').value;
  $('example').disabled = $('prompt').disabled || !!$('prompt').value;
  const placeholder = !$('agent').value ? 'Choose a provider below' : state.running ? 'Send a follow-up…' : 'Message Obox…';
  $('prompt').placeholder = offline ? 'Reconnecting…' : !state.screen ? 'Screen unavailable' : manual ? 'Release control to chat' : placeholder;
  $('submit').disabled = blocked || $('prompt').disabled || !$('prompt').value.trim();
  $('submit').title = state.running ? 'Queue message' : 'Send';
  $('submit').setAttribute('aria-label', $('submit').title);
  $('stop').hidden = !state.running;
  $('stop').disabled = blocked;
  $('stop').title = state.queued?.length ? 'Stop task and cancel queued messages' : 'Stop task';
  $('stop').setAttribute('aria-label', $('stop').title);
  for (const button of $('queue').querySelectorAll('button')) button.disabled = blocked;
  $('clear-chat').hidden = state.desktopOnly || !state.messages.length;
  $('clear-chat').disabled = blocked || state.running;
  $('take-control').hidden = !state.control || !state.screen;
  $('take-control').disabled = blocked || frame.hidden;
  let hint = 'On your Mac, select Allow next to Mouse and keyboard in Open Box Driver.';
  if (state.controlPermission) hint = 'macOS access granted. Select Allow next to Mouse and keyboard in Open Box Driver.';
  if (state.controlPending) hint = 'Waiting for Accessibility on your Mac. If it’s already on, use Restart Driver in Open Box and pair again.';
  if (state.driverOpen && state.controlPermission && state.inputEnabled) hint = 'Hide Driver settings on your Mac to let Obox use apps.';
  $('control-note').textContent = hint;
  $('control-note').hidden = !state.screen || state.control;
  cursorButton.hidden = !state.screen || offline || frame.hidden;
  $('expand-view').hidden = !state.screen && !$('workspace').classList.contains('expanded');
}

$('example').onclick = () => {
  $('prompt').value = $('example').textContent.trim();
  $('prompt').focus();
  updateActions();
};
$('agent').onchange = $('prompt').oninput = updateActions;
$('prompt').onkeydown = event => {
  if (event.key === 'Enter' && !event.shiftKey && !event.isComposing && !matchMedia('(pointer: coarse)').matches) {
    event.preventDefault();
    $('composer').requestSubmit();
  }
};
$('composer').onsubmit = async event => {
  event.preventDefault();
  const prompt = $('prompt');
  const original = prompt.value;
  const text = original.trim();
  if (!text || !state || $('submit').disabled) return;
  if (new TextEncoder().encode(text).length > 16384) return notify('Send a shorter message (16 KB maximum).');
  prompt.value = '';
  prompt.focus({ preventScroll: true });
  if (!await action('chat', { agent: $('agent').value, text }) && state && !prompt.value) {
    prompt.value = original;
    updateActions();
  }
};
$('stop').onclick = () => action('stop');
$('clear-chat').onclick = () => ask('Clear conversation?', 'The messages in this session will be removed.', 'Clear', () => action('clear'));
$('disconnect').onclick = () => {
  if (offline) return disconnectOffline();
  ask('Disconnect this browser?', state.desktopOnly ? 'You’ll need another code to reconnect.' : 'This ends your session and stops the current task. You’ll need another code to reconnect.', 'Disconnect', () => {
    stopFrames();
    action('logout');
  });
};

const cursorButton = $('show-cursor');
const layer = $('pointer-layer');
const cursor = $('cursor');
let showCursor = true, pointerTimer, lastClick = 0;
try { showCursor = localStorage.getItem('obox.cursor') !== 'off'; } catch {}
cursorButton.setAttribute('aria-pressed', String(showCursor));
cursorButton.onclick = () => {
  showCursor = !showCursor;
  cursorButton.setAttribute('aria-pressed', String(showCursor));
  try { localStorage.setItem('obox.cursor', showCursor ? 'on' : 'off'); } catch {}
  clearPointer();
  notify('Cursor and clicks ' + (showCursor ? 'shown' : 'hidden') + '. Control unchanged.', 1800);
};

function clearPointer() {
  clearTimeout(pointerTimer);
  layer.hidden = true;
  cursor.removeAttribute('style');
  $('clicks').replaceChildren();
  // The next frame establishes a baseline so old clicks never replay on resume.
  lastClick = null;
}

// Both input and feedback use the same centered object-fit: contain rectangle.
function displayRect(image = frame) {
  const rect = frame.getBoundingClientRect();
  const scale = Math.min(rect.width / image.naturalWidth, rect.height / image.naturalHeight);
  const width = image.naturalWidth * scale, height = image.naturalHeight * scale;
  return { width, height, left: rect.left + (rect.width - width) / 2, top: rect.top + (rect.height - height) / 2 };
}
function sizeLayer(image) {
  const { width, height } = displayRect(image);
  if (!width || !height) return clearPointer();
  layer.style.width = width + 'px';
  layer.style.height = height + 'px';
}
new ResizeObserver(() => { if (!layer.hidden) sizeLayer(frame); }).observe(frame);

function validPoint(point) {
  return point && Number.isFinite(point.x) && Number.isFinite(point.y) &&
    point.x >= 0 && point.x <= 1 && point.y >= 0 && point.y <= 1;
}
function position(element, point) {
  element.style.left = point.x * 100 + '%';
  element.style.top = point.y * 100 + '%';
}
function drawPointer(header, image, started) {
  const remaining = 1200 - (performance.now() - started);
  if (!showCursor || document.hidden || !state?.screen || frame.hidden || remaining <= 0 ||
      !header || header.length > 4096) return clearPointer();
  let point;
  try { point = JSON.parse(atob(header)); } catch { return clearPointer(); }
  if (!validPoint(point) || !Array.isArray(point.clicks) || point.clicks.length > 8) return clearPointer();

  clearTimeout(pointerTimer);
  pointerTimer = setTimeout(clearPointer, remaining);
  layer.hidden = false;
  sizeLayer(image);
  if (layer.hidden) return;
  position(cursor, point);
  const baseline = lastClick === null;
  if (baseline) lastClick = 0;
  for (const click of point.clicks) {
    if (!validPoint(click) || !Number.isSafeInteger(click.id) || click.id <= lastClick ||
        (click.count !== 1 && click.count !== 2)) continue;
    lastClick = click.id;
    if (baseline) continue;
    for (let i = 0; i < click.count; i++) {
      const ring = document.createElement('span');
      ring.className = i ? 'click-ring second' : 'click-ring';
      position(ring, click);
      $('clicks').append(ring);
      setTimeout(() => ring.remove(), 800);
    }
  }
}

function showScreenNote(title, help) {
  $('screen-note').hidden = false;
  $('screen-title').textContent = title;
  $('screen-help').textContent = help;
}
let missedFrames = 0;
function stopFrames() {
  frameVersion++;
  missedFrames = 0;
  clearPointer();
  cursorButton.hidden = true;
  clearTimeout(frameTimer);
  frameTimer = null;
  setManual(false);
  frame.hidden = true;
  if (frame.hasAttribute('src')) {
    URL.revokeObjectURL(frame.src);
    frame.removeAttribute('src');
  }
}
// Load the next JPEG before replacing the live image. A browser can reject
// decode() during layout changes even when the image loads successfully.
function loadFrame(url) {
  return new Promise((resolve, reject) => {
    const image = new Image();
    const timer = setTimeout(() => reject(new Error('Image load timed out')), 3000);
    image.onload = () => { clearTimeout(timer); resolve(image); };
    image.onerror = () => { clearTimeout(timer); reject(new Error('Invalid image')); };
    image.src = url;
  });
}
async function nextFrame() {
  const version = ++frameVersion;
  frameTimer = -1;
  const started = performance.now();
  let delay = 325;
  try {
    const { blob, pointer } = await request('frame');
    if (version !== frameVersion) return;
    if (!blob.size || blob.type !== 'image/jpeg') throw new Error();
    const url = URL.createObjectURL(blob);
    let image;
    try { image = await loadFrame(url); }
    catch (error) { URL.revokeObjectURL(url); throw error; }
    if (version !== frameVersion) return URL.revokeObjectURL(url);
    const previous = frame.getAttribute('src');
    frame.src = url;
    frame.hidden = false;
    if (previous) URL.revokeObjectURL(previous);
    missedFrames = 0;
    $('screen-note').hidden = true;
    // Cursor metadata is optional. Its rendering must never blank the desktop.
    try { drawPointer(pointer, image, started); } catch { clearPointer(); }
    updateActions();
  } catch (error) {
    if (version !== frameVersion) return;
    if (error.status === 401) return reset('Session ended. Pair again to reconnect.');
    clearPointer();
    setManual(false);
    if (error.status || ++missedFrames >= 2 || frame.hidden) {
      stopFrames();
      showScreenNote('Reconnecting to display…', 'Retrying the live view automatically.');
      delay = 600;
    }
    updateActions();
  }
  frameTimer = setTimeout(nextFrame, Math.max(20, delay - (performance.now() - started)));
}
function expand(on) {
  $('workspace').classList.toggle('expanded', on);
  $('expand-icon').setAttribute('href', on ? '#shrink' : '#expand');
  $('expand-view').title = on ? 'Exit expanded view' : 'Expand desktop';
  $('expand-view').setAttribute('aria-label', $('expand-view').title);
}
$('expand-view').onclick = () => expand(!$('workspace').classList.contains('expanded'));
document.addEventListener('keydown', event => {
  if (event.key === 'Escape' && !$('confirm').open) {
    if (manual) setManual(false);
    else expand(false);
  }
});

function setManual(on) {
  if (on === manual) return;
  manual = on;
  inputVersion++;
  clearTimeout(clickTimer);
  gesture = lastTap = null;
  $('desktop').classList.toggle('manual', manual);
  $('take-control').setAttribute('aria-pressed', String(manual));
  $('take-control').querySelector('span').textContent = manual ? 'Release control' : 'Take control';
  frame.tabIndex = manual ? 0 : -1;
  $('keys').hidden = !manual;
  $('type-text').value = '';
  if (manual) frame.focus();
  updateActions();
}
$('take-control').onclick = () => {
  if (!state.running) return setManual(!manual);
  ask('Stop the task?', 'Obox will stop the current task and cancel any queued messages before you take control.', 'Stop and take control', async () => {
    if (!await action('stop')) return;
    for (let i = 0; state?.running && i < 8; i++) {
      await new Promise(resolve => setTimeout(resolve, 350));
      await refresh();
    }
    if (state?.running) notify('The agent is still stopping. Try again in a moment.');
    else if (state?.control && !frame.hidden && !document.hidden) setManual(true);
  });
};

// Send controls in order. Releasing control invalidates pending input.
let inputs = Promise.resolve();
function input(data) {
  const version = inputVersion;
  inputs = inputs.then(async () => {
    if (!manual || version !== inputVersion || frame.hidden || document.hidden) return;
    try {
      await request('input', data);
    } catch (error) {
      if (version !== inputVersion) return;
      if (error.status === 401) return reset('Session ended. Pair again to reconnect.');
      setManual(false);
      notify(error.message);
    }
  });
}
$('keys').onsubmit = event => {
  event.preventDefault();
  input({ type: 'text', text: $('type-text').value });
  $('type-text').value = '';
};
for (const button of document.querySelectorAll('[data-key]')) {
  button.onclick = () => input({ type: 'key', key: button.dataset.key });
}
frame.onkeydown = event => {
  if (!manual || event.metaKey || event.ctrlKey || event.altKey || event.isComposing) return;
  const key = { Enter: 'return', Backspace: 'delete', ArrowUp: 'up', ArrowDown: 'down', ArrowLeft: 'left', ArrowRight: 'right' }[event.key];
  if (key) input({ type: 'key', key });
  else if ([...event.key].length === 1) input({ type: 'text', text: event.key });
  else return;
  event.preventDefault();
};

function coordinates(event) {
  const rect = displayRect();
  const point = { x: (event.clientX - rect.left) / rect.width, y: (event.clientY - rect.top) / rect.height };
  return validPoint(point) ? point : null;
}
let clickTimer, gesture, lastTap;
frame.onpointerdown = event => {
  if (!manual || !event.isPrimary || event.button !== 0) return;
  gesture = { x: event.clientX, y: event.clientY, time: performance.now() };
};
frame.onpointercancel = () => { gesture = null; };
frame.oncontextmenu = event => {
  if (!manual) return;
  event.preventDefault();
  gesture = null;
  const point = coordinates(event);
  if (point) input({ type: 'rightClick', ...point });
};
frame.onpointerup = event => {
  if (!event.isPrimary || !manual || !gesture) return;
  const start = gesture;
  gesture = null;
  const point = coordinates(event);
  if (!point) return;
  const dy = start.y - event.clientY;
  if (Math.abs(dy) > 10) return input({ type: 'scroll', dy, ...point });
  if (Math.abs(start.x - event.clientX) > 10) return;
  if (performance.now() - start.time > 550) return input({ type: 'rightClick', ...point });
  if (lastTap && Math.hypot(event.clientX - lastTap.x, event.clientY - lastTap.y) < 12) {
    clearTimeout(clickTimer);
    lastTap = null;
    input({ type: 'doubleClick', ...point });
  } else {
    const version = inputVersion;
    lastTap = start;
    clickTimer = setTimeout(() => {
      if (lastTap === start) lastTap = null;
      if (version === inputVersion) input({ type: 'click', ...point });
    }, 250);
  }
};
let wheelDelay, wheelAmount = 0;
frame.addEventListener('wheel', event => {
  const point = coordinates(event);
  if (!manual || !point) return;
  event.preventDefault();
  wheelAmount += event.deltaY * (event.deltaMode === 1 ? 18 : 1);
  if (wheelDelay) return;
  const version = inputVersion;
  wheelDelay = setTimeout(() => {
    if (version === inputVersion) input({ type: 'scroll', dy: wheelAmount, ...point });
    wheelAmount = 0;
    wheelDelay = null;
  }, 70);
}, { passive: false });

function pause() {
  stateVersion++; // Ignore any poll that began before the page was hidden.
  clearTimeout(stateTimer);
  concealSession();
  $('workspace').hidden = true;
}

document.addEventListener('visibilitychange', () => {
  document.body.classList.toggle('concealed', document.hidden);
  if (document.hidden) pause();
  else refresh();
});
window.addEventListener('pagehide', () => {
  pause();
  $('cancel-approval').onclick?.();
  $('prompt').value = code.value = '';
  drawCode();
});
window.addEventListener('pageshow', event => {
  document.body.classList.toggle('concealed', document.hidden);
  if (event.persisted) refresh();
});

refresh();
