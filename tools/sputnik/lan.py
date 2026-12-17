import argparse
import ipaddress
import json
import msvcrt
import secrets
import traceback
from contextlib import ExitStack
from hashlib import sha256
from html import escape
from http.cookies import CookieError, SimpleCookie
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from threading import Lock

from dialogue import Notebook, correction_context, save_json
from model import Sputnik, model_paths
from personality import DESCRIPTION_LIMIT, FIELDS, load_profile
from web_access import WebAccess


LOCAL = Path(__file__).parent / ".local"
PAGE = """<!doctype html>
<html lang="ru"><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">
<title>Спутник</title>
<style>
body { background:#f3f3f3; color:#212121; font:1rem "Segoe UI",system-ui; margin:0 auto; max-width:54rem; padding:1rem; height:calc(100dvh - 2rem); display:flex; flex-direction:column }
h1 { margin:0 0 .4rem; font-size:1.3rem }
#connection { display:flex; align-items:center; gap:.4rem; margin:.25rem 0; font-size:.9rem }
#connection::before { content:""; width:.55rem; height:.55rem; border-radius:50%; background:#737373 }
#connection[data-state="online"]::before { background:#21823b }
#connection[data-state="offline"]::before { background:#b62732 }
#messages { flex:1; min-height:3rem; overflow:auto; margin:.5rem 0; background:#fff; border:1px solid #9a9a9a; padding:.65rem }
#messages div { white-space:pre-wrap; overflow-wrap:anywhere; margin:0 0 .85rem }
form { display:flex; gap:.5rem } input { min-width:0; flex:1 } input,button { font:inherit; padding:.4rem .65rem; border:1px solid #969696; border-radius:.2rem }
button { background:#fafafa; color:inherit } #status { min-height:1.5em; margin:.25rem 0 }
button:disabled { opacity:.55 } [hidden] { display:none !important }
.actions { display:flex; gap:.4rem; flex-wrap:wrap; margin:.4rem 0 }
dialog { max-width:min(44rem, calc(100vw - 3rem)); max-height:80dvh; overflow:auto }
#author-dialog { width:min(44rem, calc(100vw - 3rem)); box-sizing:border-box }
dialog textarea { display:block; box-sizing:border-box; width:100%; min-height:6rem; font:inherit }
dialog label { display:block; margin:.5rem 0 }
#scales fieldset { display:grid; grid-template-columns:repeat(3,minmax(0,1fr)); gap:.5rem;
  min-inline-size:0; align-items:start; margin:.5rem 0 }
#scales label { min-width:0; margin:0 }
#scales textarea { min-height:2.1rem; field-sizing:content; resize:vertical; overflow-wrap:anywhere; padding:.25rem }
#scales select { margin-inline-start:.35rem; max-width:100% }
#scales button { justify-self:start }
@media (max-width:38rem) { #scales fieldset { grid-template-columns:minmax(0,1fr) } }
#sunflower { flex:none; display:grid; place-items:center; filter:grayscale(1); background:#fff; padding:.2rem .35rem }
#sunflower.flash { filter:none; background:#ffdf62; animation:sunflower-flash 1s ease-out }
.flower-head { position:relative; isolation:isolate; display:grid; place-items:center; width:2rem; height:2rem }
.flower-head::before { content:""; position:absolute; inset:0; z-index:-1; border-radius:50%;
  background:repeating-conic-gradient(#f9bc36 0deg 21deg, transparent 21deg 30deg) }
.flower-face { display:flex; align-items:center; justify-content:center; gap:2px; width:1.5rem; height:1.5rem;
  border-radius:50%; background:#633b25; box-shadow:inset 0 0 0 1px #98602b }
.cat-eye { display:grid; place-items:center; overflow:hidden; width:8px; height:7px; background:#e9df91;
  border-radius:100% 20%; transform:rotate(26deg) }
.cat-eye::after { content:""; width:2px; height:6px; border-radius:50%; background:#1b1814;
  transform:rotate(-26deg) translate(var(--gaze-x, 0), var(--gaze-y, 0)) }
@keyframes sunflower-flash { 35% { background:#fff7bd } 65% { background:#ffcb27 } }
@media (prefers-reduced-motion:reduce) { #sunflower.flash { animation:none } }
</style>
<body data-chat-storage="<!-- chat storage -->">
<h1>Спутник</h1>
<p id="connection" role="status">Проверяю связь…</p>
<!-- personality -->
<p id="status" role="status"></p>
<section id="messages" role="log" aria-label="Разговор"></section>
<!-- review -->
<form id="composer"><input id="question" aria-label="Реплика" placeholder="Напиши Спутнику" maxlength="1600" required>
<button id="send" disabled>Сказать</button><!-- sunflower --></form>
<!-- author -->
<script>
const messages = document.querySelector('#messages');
const form = document.querySelector('#composer');
const question = document.querySelector('#question');
const send = document.querySelector('#send');
const status = document.querySelector('#status');
const connection = document.querySelector('#connection');
let connected = false;
let context = [];
let reviewContext = [];
let draftLine;
let draft = '';
let directions = [];
let busy = false;
let trainingBusy = false;
let queuedQuestion = '';
const review = document.querySelector('#review');
const learned = document.querySelector('#learned');
const retry = document.querySelector('#retry');
const storageId = document.body.dataset.chatStorage;
const storageKey = storageId ? 'sputnik-chat:' + storageId : '';
function saveChat() {
  if (!storageKey) return;
  const lines = Array.from(messages.children);
  const state = JSON.stringify({
    lines:lines.map(line => line.textContent), draftIndex:lines.indexOf(draftLine),
    context, reviewContext, draft, directions, question:question.value
  });
  for (const storage of ['sessionStorage', 'localStorage']) {
    try { window[storage].setItem(storageKey, state); }
    catch {}
  }
}
function restoreChat() {
  if (!storageKey) return;
  let state;
  for (const storage of ['sessionStorage', 'localStorage']) {
    try { state = JSON.parse(window[storage].getItem(storageKey)); }
    catch {}
    if (state) break;
  }
  if (!state || !Array.isArray(state.lines) || !Array.isArray(state.context)
      || !Array.isArray(state.reviewContext) || !Array.isArray(state.directions)) return;
  for (const text of state.lines) {
    const line = document.createElement('div');
    line.textContent = text;
    messages.append(line);
  }
  context = state.context;
  reviewContext = state.reviewContext;
  draft = state.draft;
  directions = state.directions;
  draftLine = messages.children[state.draftIndex];
  question.value = state.question;
  if (Array.isArray(state.pendingReplies) && state.pendingReplies.length) {
    const oldChoices = Array.from(messages.children).slice(-state.pendingReplies.length);
    if (!draftLine) draftLine = oldChoices.shift();
    oldChoices.forEach(line => line.remove());
    selectDraft(state.pendingReplies[0]);
    saveChat();
  }
  messages.scrollTop = messages.scrollHeight;
}
const sunflower = document.querySelector('#sunflower');
let lastPulse = Number(sunflower?.dataset.pulse ?? 0);
let flashTimer;
function showPulse(pulse) {
  if (pulse > lastPulse) {
    sunflower.classList.remove('flash');
    void sunflower.offsetWidth;
    sunflower.classList.add('flash');
    clearTimeout(flashTimer);
    flashTimer = setTimeout(() => sunflower.classList.remove('flash'), 1000);
  }
  lastPulse = Math.max(lastPulse, pulse);
}
async function sunflowerRequest(method) {
  const response = await fetch(location.pathname + 'sunflower', {method});
  if (!response.ok) throw new Error();
  const data = await response.json();
  showPulse(data.pulse);
  setTraining(data);
}
if (sunflower) {
  const eyes = Array.from(sunflower.querySelectorAll('.cat-eye'));
  const reduceMotion = matchMedia('(prefers-reduced-motion: reduce)');
  function resetEyes() {
    for (const eye of eyes) {
      eye.style.removeProperty('--gaze-x');
      eye.style.removeProperty('--gaze-y');
    }
  }
  window.addEventListener('pointermove', event => {
    if (event.pointerType === 'touch' || reduceMotion.matches) return;
    for (const eye of eyes) {
      const bounds = eye.getBoundingClientRect();
      const dx = event.clientX - (bounds.left + bounds.width / 2);
      const dy = event.clientY - (bounds.top + bounds.height / 2);
      const range = Math.max(12, Math.hypot(dx, dy));
      eye.style.setProperty('--gaze-x', 2 * dx / range + 'px');
      eye.style.setProperty('--gaze-y', 1.15 * dy / range + 'px');
    }
  }, {passive:true});
  document.documentElement.addEventListener('pointerleave', resetEyes);
  window.addEventListener('blur', resetEyes);
  reduceMotion.addEventListener('change', resetEyes);
  async function pollSunflower() {
    try { await sunflowerRequest('GET'); }
    catch {}
    finally { setTimeout(pollSunflower, 1000); }
  }
  sunflower.addEventListener('click', async () => {
    try { await sunflowerRequest('POST'); }
    catch { status.textContent = 'Не удалось отправить подсолнух. Попробуй ещё раз.'; }
  });
  pollSunflower();
}
function show(name, text) {
  const line = document.createElement('div');
  line.textContent = name + ': ' + text;
  messages.append(line);
  line.scrollIntoView({block:'nearest'});
  return line;
}
async function request(action, payload) {
  const response = await fetch(location.pathname + action, payload === undefined ? {} : {
    method:'POST', headers:{'Content-Type':'application/json'}, body:JSON.stringify(payload)
  });
  if (!response.headers.get('Content-Type')?.includes('application/json')) {
    throw new Error('Спутник пока недоступен. Попробуй ещё раз.');
  }
  const data = await response.json();
  if (!response.ok) throw new Error(data.error);
  return data;
}
function refresh() {
  send.disabled = !connected || (busy && (!trainingBusy || Boolean(queuedQuestion)));
  if (review) {
    for (const button of review.querySelectorAll('button[data-draft]')) button.disabled = busy || !draft;
    document.querySelector('#new-chat').disabled = busy;
    retry.disabled = busy;
  }
}
async function checkConnection() {
  try {
    const response = await fetch('/health', {cache:'no-store', signal:AbortSignal.timeout(3500)});
    connected = response.ok && await response.text() === 'Sputnik ready';
  } catch {
    connected = false;
  }
  const state = connected ? 'online' : 'offline';
  if (connection.dataset.state !== state) {
    connection.dataset.state = state;
    connection.textContent = connected ? 'Спутник на связи' : 'Связи со Спутником нет';
    refresh();
  }
  setTimeout(checkConnection, 5000);
}
function setTraining(data) {
  if (!learned || data.learned === undefined) return;
  learned.textContent = 'Передано в обучение: ' + data.learned;
  if (data.pending !== undefined) retry.hidden = !data.pending;
}
function selectDraft(reply) {
  draft = reply;
  context = [...reviewContext, {role:'assistant', content:reply}];
  if (draftLine) draftLine.textContent = 'Спутник: ' + reply;
  else draftLine = show('Спутник', reply);
  refresh();
}
function outputReply(data) {
  setTraining(data);
  selectDraft(data.answer);
}
async function perform(message, action, errorLine = status) {
  busy = true;
  refresh();
  status.textContent = message;
  try {
    await action();
    status.textContent = '';
  } catch (error) {
    status.textContent = '';
    errorLine.textContent = error.message;
  } finally {
    busy = false;
    saveChat();
    refresh();
  }
}
async function sendQuestion(text) {
  const turn = [...context.slice(-80), {role:'user', content:text}];
  let characters = turn.reduce((total, message) => total + message.content.length, 0);
  while (turn.length > 1 && characters > 40_000) {
    characters -= turn[0].content.length + turn[1].content.length;
    turn.splice(0, 2);
  }
  await perform('Спутник думает…', async () => {
    const data = await request('answer', review ? {context:turn} : turn);
    show('Ты', text);
    reviewContext = turn;
    draft = '';
    draftLine = undefined;
    directions = [];
    outputReply(data);
    if (question.value.trim() === text) question.value = '';
  });
  question.focus();
}
form.addEventListener('submit', event => {
  event.preventDefault();
  const text = question.value.trim();
  if (!text || send.disabled) return;
  if (trainingBusy) {
    queuedQuestion = text;
    status.textContent = 'Спутник учится. Реплика ждёт ответа…';
    refresh();
    return;
  }
  sendQuestion(text);
});
if (review) {
  const editor = document.querySelector('#reply-dialog');
  const replyText = editor.querySelector('textarea');
  let editing;
  for (const action of ['correct', 'edit']) {
    document.querySelector('#' + action).addEventListener('click', () => {
      editing = action === 'edit';
      editor.querySelector('label').textContent = editing ? 'Вписать реплику' : 'Что изменить в ответе?';
      editor.querySelector('output').textContent = '';
      replyText.value = editing ? draft : '';
      editor.showModal();
    });
  }
  document.querySelector('#reply-cancel').onclick = () => editor.close();
  editor.querySelector('form').addEventListener('submit', async event => {
    event.preventDefault();
    const text = replyText.value.trim();
    if (!text || busy) return;
    await perform(editing ? 'Проверяю реплику…' : 'Спутник исправляет ответ…', async () => {
      if (editing) {
        await request('edit', {answer:text});
        selectDraft(text);
      } else {
        const nextDirections = [...directions, text];
        const data = await request('answer', {context:reviewContext, directions:nextDirections});
        directions = nextDirections;
        outputReply(data);
      }
      editor.close();
    }, editor.querySelector('output'));
  });
  async function train(action) {
    trainingBusy = true;
    await perform('Спутник учится…', action);
    trainingBusy = false;
    const text = queuedQuestion;
    queuedQuestion = '';
    if (text) await sendQuestion(text);
    else refresh();
  }
  document.querySelector('#approve').onclick = () => train(async () => {
    try {
      setTraining(await request('approve', {context:reviewContext, answer:draft}));
      draft = '';
      directions = [];
      show('Обучение', 'Ответ одобрен.');
    } catch (error) {
      setTraining(await request('learned'));
      throw error;
    }
  });
  retry.onclick = () => train(async () => setTraining(await request('learn', {})));
  document.querySelector('#new-chat').onclick = () => {
    context = [];
    reviewContext = [];
    draft = '';
    draftLine = undefined;
    directions = [];
    messages.replaceChildren();
    question.value = '';
    status.textContent = '';
    saveChat();
    refresh();
    question.focus();
  };
  restoreChat();
  question.addEventListener('input', saveChat);
  request('learned').then(setTraining).catch(() => {});
  refresh();
}
checkConnection();
// author script
</script></body></html>"""

REVIEW = """<section id="review">
<div class="actions">
<button id="approve" data-draft>Это он</button><button id="correct" data-draft>Поправить ответ</button>
<button id="edit" data-draft>Вписать реплику</button></div>
<div class="actions"><button id="retry" hidden>Повторить обучение</button><!-- author button -->
<button id="new-chat">Новый разговор</button><output id="learned"></output>
</div>
</section>
<dialog id="reply-dialog">
<form style="display:block"><label for="reply"></label>
<textarea id="reply" maxlength="12000" required></textarea>
<div class="actions"><button>Применить</button><button id="reply-cancel" type="button">Отмена</button></div>
<output role="status"></output>
</form></dialog>"""

PERSONALITY = """<details>
<summary>Личность Спутника</summary>
<p style="white-space:pre-wrap;overflow-wrap:anywhere">{description}</p>
</details>"""

AUTHOR = """<dialog id="author-dialog"><form style="display:block">
<h2>Личность Спутника</h2>
<label>Краткое описание для участников<textarea name="description" maxlength="1200"></textarea></label>
<label>Отличительные черты · по одной на строку<textarea name="traits"></textarea></label>
<div id="scales"></div>
<div class="actions"><button type="button" id="add-scale">Добавить шкалу</button>
<button>Сохранить</button><button type="button" id="author-cancel">Отмена</button></div>
<p id="author-status" role="status"></p></form></dialog>"""

AUTHOR_SCRIPT = r"""
const author = document.querySelector('#author-dialog');
const authorForm = author.querySelector('form');
const scales = document.querySelector('#scales');
const authorStatus = document.querySelector('#author-status');
const nativeFieldSizing = CSS.supports('field-sizing', 'content');
let version;
let canEditProfile;
function fitScaleField(field) {
  if (nativeFieldSizing) return;
  field.style.height = 'auto';
  field.style.height = field.scrollHeight + (field.offsetHeight - field.clientHeight) + 'px';
}
function fitScaleFields() {
  if (!nativeFieldSizing && author.open) scales.querySelectorAll('textarea').forEach(fitScaleField);
}
function addScale(scale) {
  const row = document.createElement('fieldset');
  for (const [name, title] of [['name','Характеристика'], ['low','−5'], ['high','+5'], ['score','Степень']]) {
    const label = document.createElement('label');
    label.textContent = title;
    const field = document.createElement(name === 'score' ? 'select' : 'textarea');
    field.name = name;
    if (name === 'score') {
      field.add(new Option('Не задано', ''));
      for (let n = -5; n <= 5; n++) field.add(new Option(n > 0 ? '+' + n : n, n));
    }
    field.value = scale[name] ?? '';
    field.required = name === 'name';
    field.disabled = name === 'score' && !canEditProfile;
    if (name !== 'score') field.readOnly = !canEditProfile;
    if (name !== 'score') {
      field.rows = 1;
      field.addEventListener('input', () => fitScaleField(field));
    }
    label.append(field);
    row.append(label);
  }
  if (canEditProfile) {
    const remove = document.createElement('button');
    remove.type = 'button';
    remove.textContent = 'Удалить шкалу';
    remove.onclick = () => row.remove();
    row.append(remove);
  }
  scales.append(row);
  if (author.open) row.querySelectorAll('textarea').forEach(fitScaleField);
}
document.querySelector('#open-author').onclick = async () => {
  try {
    const data = await request('profile');
    version = data.version;
    canEditProfile = data.canEditProfile;
    authorForm.elements.description.readOnly = !canEditProfile;
    document.querySelector('#add-scale').hidden = !canEditProfile;
    authorForm.elements.description.value = data.profile.description ?? '';
    authorForm.elements.traits.value = data.profile.traits.join('\n');
    scales.replaceChildren();
    data.profile.scales.forEach(addScale);
    authorStatus.textContent = '';
    author.showModal();
    fitScaleFields();
  } catch (error) { status.textContent = error.message; }
};
document.querySelector('#add-scale').onclick = () => addScale({});
window.addEventListener('resize', fitScaleFields);
document.querySelector('#author-cancel').onclick = () => author.close();
authorForm.onsubmit = async event => {
  event.preventDefault();
  const description = authorForm.elements.description.value.trim();
  const traits = authorForm.elements.traits.value.split(/\r?\n/).map(line => line.trim()).filter(Boolean);
  const payload = {version, traits};
  if (canEditProfile) {
    payload.description = description;
    payload.scales = Array.from(scales.children, row => {
      const scale = Object.fromEntries(Array.from(row.querySelectorAll('textarea,select'), field => [field.name, field.value.trim()]));
      scale.score = scale.score === '' ? null : Number(scale.score);
      return scale;
    });
  }
  const save = authorForm.querySelector('button:not([type])');
  save.disabled = true;
  try {
    await request('profile', payload);
    if (canEditProfile) document.querySelector('details p').textContent = description || 'Автор пока не добавил описание.';
    author.close();
  } catch (error) { authorStatus.textContent = error.message; }
  finally { save.disabled = false; }
};
"""

INVITE = """<!doctype html><html lang="ru"><meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Приглашение к Спутнику</title>
<h1>Совместное обучение Спутника</h1>
<form method="post"><button>Войти</button></form></html>"""


class ChatServer(ThreadingHTTPServer):
    daemon_threads = False

    def __init__(self, address, handler):
        super().__init__(address, handler)
        self.chat_lock = Lock()


class ChatHandler(BaseHTTPRequestHandler):
    def setup(self):
        super().setup()
        self.connection.settimeout(15)

    def log_message(self, *_):
        pass

    def session(self):
        try:
            cookie = SimpleCookie(self.headers.get("Cookie", "")).get("sputnik")
        except CookieError:
            return None
        return self.server.access.session(cookie.value) if cookie is not None else None

    def allowed(self, suffix=""):
        address = ipaddress.ip_address(self.client_address[0])
        if address not in self.server.network:
            return False
        if self.server.notebook is None:
            return self.path == f"/{self.server.key}/{suffix}"
        if self.path != f"/chat/{suffix}":
            return False
        return self.session() is not None

    def invitation(self):
        if self.server.notebook is None:
            return None
        prefix = "/invite/"
        if self.path.startswith(prefix):
            token = self.path[len(prefix):]
            if self.server.access.can_enter(token):
                return token
        return None

    def send_content(self, status, data, kind):
        self.send_response(status)
        self.send_header("Content-Type", f"{kind}; charset=utf-8")
        self.send_header("Content-Length", str(len(data)))
        self.send_header("Cache-Control", "no-store")
        self.send_header("Referrer-Policy", "no-referrer")
        self.send_header("X-Content-Type-Options", "nosniff")
        self.end_headers()
        self.wfile.write(data)

    def do_GET(self):
        if self.path == "/health":
            return self.send_content(200, b"Sputnik ready", "text/plain")
        with self.server.chat_lock:
            self.get_chat()

    def get_chat(self):
        if self.invitation():
            return self.send_content(200, INVITE.encode("utf-8"), "text/html")
        if self.server.notebook is not None and self.path.startswith("/invite/") and self.session():
            return self.redirect_to_chat()
        if self.server.notebook is not None and self.allowed("sunflower"):
            return self.send_pulse()
        if self.server.notebook is not None and self.allowed("learned"):
            return self.send_json(200, self.training_status())
        if self.server.notebook is not None and self.allowed("profile"):
            return self.send_json(200, self.read_profile())
        if not self.allowed():
            return self.send_error(404)
        page = PAGE.replace("<!-- review -->", REVIEW if self.server.notebook else "")
        session = self.session() if self.server.notebook is not None else None
        page = page.replace("<!-- chat storage -->", session[0] if session else "")
        personality = ""
        if self.server.notebook:
            path = self.server.notebook.folder / "personality.json"
            try:
                description = json.loads(path.read_text(encoding="utf-8")).get("description", "")
            except FileNotFoundError:
                description = ""
            personality = PERSONALITY.format(
                description=escape(description or "Автор пока не добавил описание.")
            )
        page = page.replace("<!-- personality -->", personality)
        sunflower = (
            f'<button type="button" id="sunflower" data-pulse="{self.server.pulse}" '
            'aria-label="Помахать подсолнухом" title="Помахать подсолнухом">'
            '<span class="flower-head" aria-hidden="true"><span class="flower-face">'
            '<span class="cat-eye"></span><span class="cat-eye"></span>'
            '</span></span></button>'
        )
        page = page.replace("<!-- sunflower -->", sunflower if self.server.notebook else "")
        if self.server.notebook is not None:
            page = page.replace("<!-- author button -->", '<button id="open-author">Личность</button>')
            page = page.replace("<!-- author -->", AUTHOR).replace("// author script", AUTHOR_SCRIPT)
        self.send_content(200, page.encode("utf-8"), "text/html")

    @property
    def profile_path(self):
        return self.server.notebook.folder / "personality.json"

    def profile_version(self):
        path = self.profile_path
        return sha256(path.read_bytes() if path.is_file() else b"").hexdigest()

    def read_profile(self):
        storage_id, author = self.session()
        profile = load_profile(self.profile_path)
        if author:
            version = self.profile_version()
        else:
            profile["traits"] = self.server.access.traits(storage_id)
            version = self.traits_version(profile["traits"])
            profile = {key: profile[key] for key in ("description", "traits", "scales") if key in profile}
        return {"profile": profile, "version": version, "canEditProfile": bool(author)}

    @staticmethod
    def traits_version(traits):
        return sha256(json.dumps(traits, ensure_ascii=False).encode("utf-8")).hexdigest()

    def update_guest_traits(self, payload, storage_id):
        if not isinstance(payload, dict) or set(payload) != {"version", "traits"}:
            return 403, {"error": "Участники могут менять только свои отличительные черты."}
        traits = payload["traits"]
        if not isinstance(traits, list) or not all(isinstance(trait, str) for trait in traits):
            raise ValueError("Не удалось прочитать отличительные черты.")
        if payload["version"] != self.traits_version(self.server.access.traits(storage_id)):
            return 409, {"error": "Список черт изменился. Открой «Личность» заново перед сохранением."}
        self.server.access.save_traits(storage_id, [trait.strip() for trait in traits if trait.strip()])
        return 200, {}

    def update_profile(self, payload):
        if not isinstance(payload, dict) or set(payload) != {"version", "description", "traits", "scales"}:
            raise ValueError("Не удалось прочитать профиль.")
        if payload["version"] != self.profile_version():
            return 409, {"error": "Профиль изменился. Открой его заново перед сохранением."}
        description, traits, scales = (payload[key] for key in ("description", "traits", "scales"))
        if not isinstance(description, str) or len(description) > DESCRIPTION_LIMIT:
            raise ValueError(f"Сократи описание до {DESCRIPTION_LIMIT} знаков.")
        if not isinstance(traits, list) or not all(isinstance(trait, str) for trait in traits):
            raise ValueError("Не удалось прочитать отличительные черты.")
        if not isinstance(scales, list):
            raise ValueError("Не удалось прочитать шкалы.")
        names = set()
        for scale in scales:
            if (not isinstance(scale, dict) or set(scale) != {*FIELDS, "score"}
                    or not all(isinstance(scale[field], str) for field in FIELDS)):
                raise ValueError("Не удалось прочитать характеристику.")
            for field in FIELDS:
                scale[field] = scale[field].strip()
            name, score = scale["name"].casefold(), scale["score"]
            if not name or name in names:
                raise ValueError("Названия характеристик должны быть непустыми и разными.")
            if score is not None and (type(score) is not int or not -5 <= score <= 5):
                raise ValueError("Степень должна быть от −5 до +5 или «Не задано».")
            names.add(name)
        profile = load_profile(self.profile_path)
        profile.update(description=description.strip(), traits=[trait.strip() for trait in traits if trait.strip()],
                       scales=scales, expanded_scales=True)
        save_json(self.profile_path, profile)
        return 200, {}

    def training_status(self):
        learned = self.server.sputnik.learned
        return {"learned": learned, "pending": learned < len(self.server.notebook.examples)}

    def train_pending(self):
        if self.training_status()["pending"]:
            self.server.sputnik.learn(self.server.notebook.examples)
        return self.training_status()

    def send_json(self, status, data):
        body = json.dumps(data, ensure_ascii=False).encode("utf-8")
        self.send_content(status, body, "application/json")

    def send_pulse(self):
        self.send_json(200, {"pulse": self.server.pulse, **self.training_status()})

    def redirect_to_chat(self, session=None):
        self.send_response(303)
        self.send_header("Location", "/chat/")
        if session is not None:
            self.send_header("Set-Cookie", f"sputnik={session}; Max-Age=31536000; Path=/; HttpOnly; Secure; SameSite=Lax")
        self.send_header("Cache-Control", "no-store")
        self.send_header("Referrer-Policy", "no-referrer")
        self.send_header("Content-Length", "0")
        self.end_headers()

    def do_POST(self):
        with self.server.chat_lock:
            self.post_chat()

    def post_chat(self):
        token = self.invitation()
        if token:
            session = self.server.access.enter(token)
            if session is None:
                return self.send_error(404)
            return self.redirect_to_chat(session)
        if self.server.notebook is not None and self.allowed("sunflower"):
            self.server.pulse += 1
            return self.send_pulse()
        action = self.path.rsplit("/", 1)[-1]
        training = self.server.notebook is not None
        guest_actions = {"answer", "approve", "edit", "learn"} if training else {"answer"}
        if training:
            guest_actions.add("profile")
        if action not in guest_actions or not self.allowed(action):
            return self.send_error(404)
        try:
            length = int(self.headers.get("Content-Length", "0"))
            if self.headers.get_content_type() != "application/json" or not 0 < length <= 300_000:
                raise ValueError("Сообщение слишком большое.")
            payload = json.loads(self.rfile.read(length))
            if action == "profile":
                storage_id, author = self.session()
                result = self.update_profile(payload) if author else self.update_guest_traits(payload, storage_id)
                return self.send_json(*result)
            if action == "learn":
                return self.send_json(200, self.train_pending())
            if action in {"approve", "edit"}:
                fields = {"context", "answer"} if action == "approve" else {"answer"}
                if not isinstance(payload, dict) or set(payload) != fields:
                    raise ValueError("Не удалось прочитать пример.")
                answer = payload["answer"]
                if not isinstance(answer, str) or not 0 < len(answer.strip()) <= 12_000:
                    raise ValueError("Проверь длину ответа.")
                answer = answer.strip()
                if action == "edit":
                    self.server.sputnik.answer_tokens(answer)
                    return self.send_json(200, {})
                context = payload["context"]
            elif training and isinstance(payload, dict):
                context = payload.get("context")
                directions = payload.get("directions", [])
                if not isinstance(directions, list) or not all(
                        isinstance(note, str) and 0 < len(note.strip()) <= 12_000 for note in directions):
                    raise ValueError("Не удалось прочитать настройки ответа.")
            else:
                context = payload
                directions = []
            if not isinstance(context, list) or not 1 <= len(context) <= 81 or len(context) % 2 == 0:
                raise ValueError("Не удалось прочитать разговор.")
            for index, turn in enumerate(context):
                role = "assistant" if index % 2 else "user"
                max_length = 12_000 if role == "assistant" else 1_600
                if (not isinstance(turn, dict) or set(turn) != {"role", "content"}
                        or turn["role"] != role or not isinstance(turn["content"], str)
                        or not 0 < len(turn["content"].strip()) <= max_length):
                    raise ValueError("Не удалось прочитать реплику.")
            model = self.server.sputnik
            if action == "approve":
                notebook = self.server.notebook
                model.prompt(context)
                model.answer_tokens(answer)
                notebook.approve(context, answer)
                data = self.train_pending()
            else:
                answer = model.replies(correction_context(context, directions) if directions else context, 1)[0]
                data = {"answer": answer, "replies": [answer]}
                if training:
                    data.update(self.training_status())
            code = 200
        except (ValueError, UnicodeError) as error:
            data, code = {"error": str(error)}, 400
        except Exception:
            traceback.print_exc()
            message = "Не удалось выполнить действие."
            data, code = {"error": message + " Попробуй ещё раз."}, 503
        self.send_json(code, data)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("address", type=ipaddress.IPv4Interface)
    parser.add_argument("--port", type=int, default=8765)
    parser.add_argument("--train", action="store_true")
    parser.add_argument("--invites", type=int, default=5)
    args = parser.parse_args()
    if args.train and not args.address.ip.is_loopback:
        parser.error("Совместное обучение запускается на 127.0.0.1 через HTTPS-туннель.")
    if not 1 <= args.invites <= 30:
        parser.error("Нужно от 1 до 30 приглашений.")
    link = LOCAL / ("training-invites.txt" if args.train else "lan-link.txt")
    key = secrets.token_urlsafe(24)
    with ExitStack() as stack:
        if args.train:
            lock = stack.enter_context((LOCAL / "chat.lock").open("a+b"))
            try:
                msvcrt.locking(lock.fileno(), msvcrt.LK_NBLCK, 1)
            except OSError:
                parser.exit(1, "Закрой другое окно обучения Спутника и попробуй снова.\n")
            access = WebAccess(LOCAL / "web-access.sqlite3", args.invites)
            stack.callback(access.close)
        server = stack.enter_context(ChatServer((str(args.address.ip), args.port), ChatHandler))
        server.network = args.address.network
        server.key = key
        server.notebook = Notebook(LOCAL) if args.train else None
        if args.train:
            server.access = access
        server.pulse = 0
        link.unlink(missing_ok=True)
        server.sputnik = Sputnik(*model_paths(), report=lambda stage: print(stage, flush=True), memory_folder=LOCAL)
        address = f"http://{args.address.ip}:{server.server_port}"
        urls = [f"{address}/invite/{token}" for token in server.access.invites()] if args.train else [f"{address}/{key}/"]
        link.write_text("\n".join(urls) + "\n", encoding="utf-8")
        if args.train:
            authors = "".join(f"{address}/invite/{token}\n" for token in server.access.invites(author=True))
            (LOCAL / "training-author-link.txt").write_text(authors, encoding="utf-8")
        print(f"Спутник готов. Адреса записаны в {link}.", flush=True)
        server.serve_forever()


if __name__ == "__main__":
    main()
