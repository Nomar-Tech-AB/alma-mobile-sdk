"""Mock of the app page in docs/CONTRACT.md, for building the SDKs without alma-widget.

Run:  python3 examples/mock-server/server.py [port]   (default 3003)
Key:  alma_app_mockmockmockmockmockmockmockmock  (any other key is refused)

GET /m/<publicId> checks the headers like the real page does and renders a small fake
chat with buttons that post every bridge message, an <input type=file> and the values
it received, so an SDK can be checked by eye and by UI tests.
"""

import base64
import html
import json
import sys
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, urlparse

MOCK_KEY = "alma_app_mockmockmockmockmockmockmockmock"

PAGE = """<!doctype html>
<html lang="sv"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">
<title>Alma (mock)</title>
<style>
  :root {{ color-scheme: light dark; font-family: -apple-system, system-ui, sans-serif; }}
  body {{ margin: 0; padding: calc(env(safe-area-inset-top) + 12px) 16px
         calc(env(safe-area-inset-bottom) + 12px); }}
  header {{ display: flex; justify-content: space-between; align-items: center; }}
  button {{ font: inherit; padding: 8px 12px; margin: 4px 0; }}
  pre {{ white-space: pre-wrap; font-size: 12px; opacity: .8; }}
  input[type=text] {{ font: inherit; width: 100%; padding: 8px; box-sizing: border-box; }}
</style></head>
<body>
<header><strong>Alma (mock)</strong>
  <button id="close" aria-label="Stäng">✕</button></header>
<p id="status">{status}</p>
<pre id="received">{received}</pre>
<p><input type="text" placeholder="Skriv ett meddelande (tangentbordstest)"></p>
<p><input type="file" accept="image/*,application/pdf"></p>
<p>
  <button data-url="https://nomar.se">open-url https</button>
  <button data-url="mailto:test@example.com">open-url mailto</button>
  <button data-url="tel:+46700000000">open-url tel</button>
  <button id="expire">error token_expired</button>
</p>
<script>
  function post(msg) {{
    if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.alma) {{
      window.webkit.messageHandlers.alma.postMessage(msg);
    }} else if (window.AlmaAndroid) {{
      window.AlmaAndroid.postMessage(JSON.stringify(msg));
    }} else {{
      console.log("bridge (none):", msg);
    }}
  }}
  document.getElementById("close").onclick = () => post({{ type: "close" }});
  document.getElementById("expire").onclick = () => post({{ type: "error", code: "token_expired" }});
  document.querySelectorAll("[data-url]").forEach(b =>
    b.onclick = () => post({{ type: "open-url", url: b.dataset.url }}));
  {on_load}
</script>
</body></html>
"""


def decode_user(value):
    if not value:
        return None
    padded = value + "=" * (-len(value) % 4)
    return json.loads(base64.urlsafe_b64decode(padded).decode("utf-8"))


class Handler(BaseHTTPRequestHandler):
    def do_GET(self):
        url = urlparse(self.path)
        if not url.path.startswith("/m/"):
            self.send_error(404)
            return
        public_id = url.path[3:]
        query = {k: v[0] for k, v in parse_qs(url.query).items()}
        key = self.headers.get("X-Alma-App-Key")
        visitor = self.headers.get("X-Alma-Visitor")
        try:
            user = decode_user(self.headers.get("X-Alma-User"))
            user_error = None
        except Exception as error:  # noqa: BLE001 - mock: show whatever went wrong
            user, user_error = None, str(error)

        received = {
            "publicId": public_id,
            "query": query,
            "visitor": visitor,
            "user": user,
            "userError": user_error,
            "acceptLanguage": self.headers.get("Accept-Language"),
        }
        ok = key == MOCK_KEY and visitor and len(visitor) == 32
        if ok:
            status, on_load = "Inloggad mot mock", 'post({ type: "ready" });'
        else:
            status = "Den här widgeten får inte användas härifrån."
            on_load = 'post({ type: "ready" }); post({ type: "error", code: "app_key_invalid" });'

        body = PAGE.format(
            status=html.escape(status),
            received=html.escape(json.dumps(received, indent=2, ensure_ascii=False)),
            on_load=on_load,
        ).encode("utf-8")
        self.send_response(200)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)
        print(json.dumps(received, ensure_ascii=False), flush=True)


if __name__ == "__main__":
    port = int(sys.argv[1]) if len(sys.argv) > 1 else 3003
    print(f"mock app page on http://0.0.0.0:{port}/m/<publicId>", flush=True)
    ThreadingHTTPServer(("0.0.0.0", port), Handler).serve_forever()
