'use strict';

const $ = id => document.getElementById(id);
const names = { codex: 'Codex', claude: 'Claude Code' };
let state, busy = false, offline = false, manual = false;
let closedOffline = false;
let stateVersion = 0, frameVersion = 0, inputVersion = 0;
let stateTimer, frameTimer, noticeTimer;
let previousMessages = '';
const frame = $('frame');

function notify(text) {
  clearTimeout(noticeTimer);
  $('notice-text').textContent = text;
  $('notice').hidden = !text;
  if (text) noticeTimer = setTimeout(() => notify(''), 5500);
}
$('dismiss').onclick = () => notify('');

async function request(path, body) {
  const options = {
    credentials: 'same-origin', mode: 'same-origin', redirect: 'error',
    cache: 'no-store', signal: AbortSignal.timeout(8000)
  };
  if (body) {
    options.method = 'POST';
    options.headers = { 'Content-Type': 'application/json', 'X-Obox': '1' };
    options.body = JSON.stringify(body);
  }
  let res;
  try {
    res = await fetch('api/' + path, options);
  } catch {
    throw new Error('Could not reach Open Box Driver. Check your network and try again.');
  }
  if (!res.ok) {
    const data = await res.json().catch(() => ({}));
    throw Object.assign(new Error(data.error || 'Request failed (' + res.status + ').'), { status: res.status });
  }
  if (path === 'frame') return res.blob();
  return res.status === 204 ? {} : res.json();
}

function ask(title, text, action, onConfirm) {
  const dialog = $('confirm');
  $('confirm-title').textContent = title;
  $('confirm-text').textContent = text;
  $('cancel').hidden = !onConfirm;
  $('proceed').textContent = action;
  $('proceed').onclick = () => { dialog.close(); onConfirm?.(); };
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

function reset(reason) {
  stateVersion++;
  clearTimeout(stateTimer);
  stopFrames();
  expand(false);
  state = null;
  previousMessages = '';
  offline = false;
  $('workspace').classList.remove('offline');
  $('workspace').hidden = true;
  $('pairing').hidden = false;
  $('confirm').close();
  $('transcript').replaceChildren();
  $('prompt').value = code.value = '';
  $('host').textContent = $('folder').textContent = '';
  drawCode();
  notify('');
  pairError(reason);
}

async function pair() {
  if (busy) return;
  if (code.value.length !== 6) {
    pairError('Enter all six digits from Open Box Driver.');
    code.focus();
    return;
  }
  closedOffline = false;
  stateVersion++;
  busy = code.disabled = $('pair-button').disabled = true;
  $('pair-label').textContent = 'Connecting…';
  pairError('');
  try {
    await request('pair', { code: code.value });
    code.value = '';
    drawCode();
    await refresh();
  } catch (error) {
    pairError(error.message);
  } finally {
    busy = code.disabled = $('pair-button').disabled = false;
    $('pair-label').textContent = 'Connect';
    if (!state) code.select();
    else updateActions();
  }
}
$('pair-form').onsubmit = event => { event.preventDefault(); pair(); };

async function refresh() {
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
    $('folder').textContent = $('folder').title = state.workspace;
    $('workspace').classList.toggle('desktop-only', !!state.desktopOnly);
    $('conversation').hidden = $('folder').hidden = !!state.desktopOnly;
    $('desktop').hidden = !state.screen && !state.desktopOnly;
    $('screen-info').hidden = !$('desktop').hidden;
    $('workspace').classList.toggle('chat-only', $('desktop').hidden);
    if (!state.desktopOnly) renderConversation();
    updateActions();
    if (state.screen && !frameTimer && !document.hidden) nextFrame();
    if (!state.screen) {
      expand(false);
      stopFrames();
      showScreenNote('Screen paused', 'Unlock the Mac, turn on Share screen in Open Box Driver settings and close the Driver window.');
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
    expand(false);
    $('confirm').close();
    $('transcript').replaceChildren();
    $('empty').hidden = $('working').hidden = true;
    previousMessages = '';
    state.messages = [];
    $('workspace').classList.add('offline');
    $('host').textContent = 'Reconnecting…';
    stopFrames();
    showScreenNote('Connection lost', 'Trying to reconnect to the Mac…');
    updateActions();
  }
  if (version === stateVersion && !document.hidden) stateTimer = setTimeout(refresh, 1250);
}

// Reject stale reads and avoid replaying actions after a lost connection.
async function action(name, data = {}) {
  if (!state || busy) return false;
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
    else notify(error.message);
  } finally {
    if (state) await refresh();
    busy = false;
    if (state) updateActions();
  }
  return done;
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
    if (available.includes(old)) agent.value = old;
    agent.dataset.options = available.join();
  }
  $('empty-title').textContent = available.length ? 'What should your Mac do?' : 'Set up chat on your Mac';
  $('empty-caption').hidden = !!available.length;
  $('example').hidden = !available.length;
  $('model').hidden = available.length < 2;
  $('composer').hidden = !available.length && !state.running;
  $('working').hidden = !state.running;
  $('empty').hidden = state.messages.length > 0 || state.running;
  const snapshot = JSON.stringify([model, state.messages]);
  if (snapshot === previousMessages) return;
  const stream = $('messages');
  const atEnd = stream.scrollHeight - stream.scrollTop - stream.clientHeight < 70;
  const items = state.messages.map(message => {
    const item = document.createElement('div');
    item.className = 'message ' + message.role;
    if (message.role !== 'user') {
      const author = document.createElement('strong');
      author.textContent = message.role === 'error' ? 'Task error' : (names[message.agent] || 'Agent');
      if (model && message.role === 'assistant') author.title = model;
      item.append(author);
    }
    item.append(document.createTextNode(message.text));
    return item;
  });
  $('transcript').replaceChildren(...items);
  if (atEnd || !previousMessages || state.messages.at(-1)?.role === 'user') stream.scrollTop = stream.scrollHeight;
  previousMessages = snapshot;
}

function updateActions() {
  if (!state) return;
  if (manual && (state.running || !state.control || offline)) setManual(false);
  const blocked = busy || offline;
  $('disconnect').disabled = busy;
  $('agent').disabled = blocked || state.running;
  $('prompt').disabled = state.desktopOnly || offline || manual || !$('agent').value;
  $('example').disabled = $('prompt').disabled || !!$('prompt').value;
  const agent = names[$('agent').value];
  const placeholder = agent && $('model').hidden ? 'Ask ' + agent + '…' : 'Send a task…';
  $('prompt').placeholder = offline ? 'Reconnecting…' : manual ? 'Release control to chat' : placeholder;
  $('submit').disabled = blocked || $('prompt').disabled || !$('prompt').value.trim();
  $('submit').hidden = state.running;
  $('stop').hidden = !state.running;
  $('stop').disabled = blocked;
  $('clear-chat').hidden = state.desktopOnly || !state.messages.length;
  $('clear-chat').disabled = blocked || state.running;
  $('take-control').hidden = !state.control || !state.screen;
  $('take-control').disabled = blocked || frame.hidden;
  $('control-note').hidden = !state.screen || state.control;
  $('expand-view').hidden = !state.screen && !$('workspace').classList.contains('expanded');
}

$('example').onclick = () => {
  $('prompt').value = $('example').textContent.trim();
  $('prompt').focus();
  updateActions();
};
$('screen-info').onclick = () => ask('Share your Mac’s screen', 'Open Settings in Open Box Driver on your Mac. Turn on Share screen, then close the Driver window to see the desktop here.', 'Done');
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
  if (!text || state.running || $('submit').disabled) return;
  if (new TextEncoder().encode(text).length > 16384) return notify('Send a shorter message (16 KB maximum).');
  if (await action('chat', { agent: $('agent').value, text }) && prompt.value === original) {
    prompt.value = '';
    updateActions();
  }
};
$('stop').onclick = () => action('stop');
$('clear-chat').onclick = () => ask('Clear conversation?', 'The messages in this session will be removed.', 'Clear', () => action('clear'));
$('disconnect').onclick = () => {
  if (offline) {
    closedOffline = true;
    return reset('Connection lost. Stop sharing on the Mac to revoke browser access.');
  }
  ask('Disconnect this browser?', state.desktopOnly ? 'You’ll need another code to reconnect.' : 'This ends your session and stops the current task. You’ll need another code to reconnect.', 'Disconnect', () => {
    setManual(false);
    action('logout');
  });
};

function showScreenNote(title, help) {
  $('screen-note').hidden = false;
  $('screen-title').textContent = title;
  $('screen-help').textContent = help;
}
function stopFrames() {
  frameVersion++;
  clearTimeout(frameTimer);
  frameTimer = null;
  setManual(false);
  frame.hidden = true;
  if (frame.hasAttribute('src')) {
    URL.revokeObjectURL(frame.src);
    frame.removeAttribute('src');
  }
}
async function nextFrame() {
  const version = ++frameVersion;
  frameTimer = -1;
  const started = performance.now();
  let delay = 325;
  try {
    const blob = await request('frame');
    if (version !== frameVersion) return;
    if (!blob.size || blob.type !== 'image/jpeg') throw new Error();
    const image = new Image();
    image.src = URL.createObjectURL(blob);
    try { await image.decode(); }
    catch (error) { URL.revokeObjectURL(image.src); throw error; }
    if (version !== frameVersion) return URL.revokeObjectURL(image.src);
    if (frame.hasAttribute('src')) URL.revokeObjectURL(frame.src);
    frame.src = image.src;
    frame.hidden = false;
    $('screen-note').hidden = true;
    updateActions();
  } catch (error) {
    if (version !== frameVersion) return;
    if (error.status === 401) return reset('Session ended. Pair again to reconnect.');
    stopFrames();
    showScreenNote('Waiting for display', 'Check Screen Recording access on the Mac.');
    delay = 1350;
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
  ask('Stop the task?', 'The agent needs to stop before you can take control of the desktop.', 'Stop and take control', async () => {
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

// Map only the visible portion of the aspect-fitted image, excluding letterboxing.
function coordinates(event) {
  const rect = frame.getBoundingClientRect();
  const scale = Math.min(rect.width / frame.naturalWidth, rect.height / frame.naturalHeight);
  const x = (event.clientX - rect.left - rect.width / 2) / (scale * frame.naturalWidth) + 0.5;
  const y = (event.clientY - rect.top - rect.height / 2) / (scale * frame.naturalHeight) + 0.5;
  return x >= 0 && x <= 1 && y >= 0 && y <= 1 ? { x, y } : null;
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

document.addEventListener('visibilitychange', () => {
  if (document.hidden) {
    clearTimeout(stateTimer);
    stopFrames();
  } else if (!busy && !closedOffline) refresh();
});

let fragment = location.hash.slice(1);
if (fragment) history.replaceState(null, '', location.pathname);
if (/^\d{6}$/.test(fragment)) {
  code.value = fragment;
  fragment = '';
  drawCode();
  pair();
} else {
  refresh();
}
