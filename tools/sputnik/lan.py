import argparse
import ipaddress
import json
import secrets
from http.server import BaseHTTPRequestHandler, HTTPServer
from pathlib import Path

from model import Sputnik, model_paths


LOCAL = Path(__file__).parent / ".local"
PAGE = """<!doctype html>
<html lang="ru"><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">
<title>Спутник</title>
<style>
body { background:#f6f1e7; color:#272c24; font:1rem system-ui; margin:0 auto; max-width:42rem; padding:1.5rem }
h1 { margin-top:0 } #messages { min-height:40vh; margin-bottom:1rem }
#messages div { white-space:pre-wrap; overflow-wrap:anywhere; margin:.65rem 0; padding:.75rem; background:#fff; border-radius:.6rem }
form { display:flex; gap:.5rem } input { min-width:0; flex:1 } input,button { font:inherit; padding:.65rem; border:1px solid #74796c; border-radius:.4rem }
button { background:#30432e; color:white } #status { min-height:1.5em }
</style>
<h1>Спутник</h1>
<section id="messages" role="log" aria-label="Разговор"></section>
<form><input id="question" aria-label="Реплика" placeholder="Напиши Спутнику" maxlength="1600" required>
<button id="send">Сказать</button></form>
<p id="status" role="status"></p>
<script>
const messages = document.querySelector('#messages');
const form = document.querySelector('form');
const question = document.querySelector('#question');
const send = document.querySelector('#send');
const status = document.querySelector('#status');
let context = [];
function show(name, text) {
  const line = document.createElement('div');
  line.textContent = name + ': ' + text;
  messages.append(line);
  line.scrollIntoView({block:'nearest'});
}
form.addEventListener('submit', async event => {
  event.preventDefault();
  const text = question.value.trim();
  if (!text || send.disabled) return;
  send.disabled = true;
  status.textContent = 'Спутник думает…';
  const turn = [...context.slice(-10), {role:'user', content:text}];
  try {
    const response = await fetch(location.pathname + 'answer', {
      method:'POST', headers:{'Content-Type':'application/json'}, body:JSON.stringify(turn)
    });
    const data = await response.json();
    if (!response.ok) throw new Error(data.error);
    show('Ты', text);
    show('Спутник', data.answer);
    context = [...turn, {role:'assistant', content:data.answer}];
    question.value = '';
    status.textContent = '';
  } catch (error) {
    status.textContent = error.message || 'Спутник пока недоступен.';
  } finally {
    send.disabled = false;
    question.focus();
  }
});
</script></html>"""


class ChatHandler(BaseHTTPRequestHandler):
    def setup(self):
        super().setup()
        self.connection.settimeout(15)

    def log_message(self, *_):
        pass

    def allowed(self, suffix=""):
        address = ipaddress.ip_address(self.client_address[0])
        return address in self.server.network and self.path == f"/{self.server.key}/{suffix}"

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
        if not self.allowed():
            return self.send_error(404)
        self.send_content(200, PAGE.encode("utf-8"), "text/html")

    def do_POST(self):
        if not self.allowed("answer"):
            return self.send_error(404)
        try:
            length = int(self.headers.get("Content-Length", "0"))
            if self.headers.get_content_type() != "application/json" or not 0 < length <= 300_000:
                raise ValueError("Сообщение слишком большое.")
            context = json.loads(self.rfile.read(length))
            if not isinstance(context, list) or not 1 <= len(context) <= 11 or len(context) % 2 == 0:
                raise ValueError("Не удалось прочитать разговор.")
            for index, turn in enumerate(context):
                role = "assistant" if index % 2 else "user"
                max_length = 12_000 if role == "assistant" else 1_600
                if (not isinstance(turn, dict) or set(turn) != {"role", "content"}
                        or turn["role"] != role or not isinstance(turn["content"], str)
                        or not 0 < len(turn["content"].strip()) <= max_length):
                    raise ValueError("Не удалось прочитать реплику.")
            data, code = {"answer": self.server.sputnik.answer(context)}, 200
        except (ValueError, UnicodeError) as error:
            data, code = {"error": str(error)}, 400
        except Exception:
            data, code = {"error": "Спутник пока не может ответить. Попробуй ещё раз."}, 503
        self.send_content(code, json.dumps(data, ensure_ascii=False).encode("utf-8"), "application/json")


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("address", type=ipaddress.IPv4Interface)
    parser.add_argument("--port", type=int, default=8765)
    args = parser.parse_args()
    link = LOCAL / "lan-link.txt"
    key = secrets.token_urlsafe(16)
    with HTTPServer((str(args.address.ip), args.port), ChatHandler) as server:
        server.network = args.address.network
        server.key = key
        server.sputnik = Sputnik(*model_paths())
        link.write_text(f"http://{args.address.ip}:{server.server_port}/{key}/", encoding="utf-8")
        server.serve_forever()


if __name__ == "__main__":
    main()
