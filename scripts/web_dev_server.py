#!/usr/bin/env python3
"""Serve a web build with the translations API proxied onto the same origin.

The translations worker sends no `Access-Control-Allow-Origin`, so a browser
discards its response when the page fetches it cross-origin -- the request
itself succeeds, which is why this looks like "no translations found" rather
than a network error. Serving the API from the app's own origin sidesteps that.

This is a development aid, not the fix. The fix is for the worker to send CORS
headers; then web builds can use the absolute URL like every other platform.

    flutter build web --dart-define=SOLA_API_BASE=
    python3 scripts/web_dev_server.py [--port 3000] [--root build/web]
"""

import argparse
import http.server
import urllib.error
import urllib.request

UPSTREAM = "https://translations.sola-9ee.workers.dev"
PROXY_PREFIXES = ("/api/", "/download")


class Handler(http.server.SimpleHTTPRequestHandler):
    # Without this the .wasm is served as octet-stream and
    # `WebAssembly.instantiateStreaming` refuses it.
    extensions_map = {
        **http.server.SimpleHTTPRequestHandler.extensions_map,
        ".wasm": "application/wasm",
        ".js": "text/javascript",
        ".mjs": "text/javascript",
        ".json": "application/json",
    }

    def do_GET(self):
        if self.path.startswith(PROXY_PREFIXES):
            self.proxy()
        else:
            super().do_GET()

    def proxy(self):
        url = UPSTREAM + self.path
        # Cloudflare answers 403 "error code: 1010" to urllib's default agent,
        # so present the browser's.
        request = urllib.request.Request(
            url,
            headers={
                "user-agent": self.headers.get("user-agent", "Mozilla/5.0"),
                "accept": self.headers.get("accept", "*/*"),
            },
        )
        try:
            with urllib.request.urlopen(request, timeout=60) as upstream:
                body = upstream.read()
                content_type = upstream.headers.get(
                    "content-type", "application/octet-stream"
                )
                status = upstream.status
        except urllib.error.HTTPError as error:
            body, content_type, status = error.read(), "text/plain", error.code
        except Exception as error:  # noqa: BLE001 - dev tool, report and move on
            body, content_type, status = str(error).encode(), "text/plain", 502

        self.log_message('proxy %s -> %s (%d bytes)', self.path, status, len(body))
        self.send_response(status)
        self.send_header("content-type", content_type)
        self.send_header("content-length", str(len(body)))
        # Same-origin already, but harmless and useful if the root moves.
        self.send_header("access-control-allow-origin", "*")
        self.end_headers()
        self.wfile.write(body)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--port", type=int, default=3000)
    parser.add_argument("--root", default="build/web")
    parser.add_argument("--bind", default="0.0.0.0")
    args = parser.parse_args()

    handler = lambda *a, **kw: Handler(*a, directory=args.root, **kw)  # noqa: E731
    server = http.server.ThreadingHTTPServer((args.bind, args.port), handler)
    print(f"serving {args.root} on {args.bind}:{args.port}, {UPSTREAM} proxied")
    server.serve_forever()


if __name__ == "__main__":
    main()
