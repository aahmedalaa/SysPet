#!/usr/bin/env python3
"""SysPet web server (zero dependencies). Serves ./public and a few read-only /data files."""
import json
import os
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer

HERE = os.path.dirname(os.path.abspath(__file__))
STATIC_DIR = os.environ.get("STATIC_DIR", os.path.join(HERE, "public"))
DATA_DIR = os.environ.get("DATA_DIR", "/data")
PORT = int(os.environ.get("PORT", "8080"))

# Whitelist: only these files are exposed, and only their last N bytes are sent
# (history.csv grows forever; the browser only needs the last hour = ~720 rows).
TAIL_BYTES = {
    "history.csv": 256 * 1024,
    "guard_events.csv": 8 * 1024,
    "brain_prediction.csv": 8 * 1024,
    "alerts.log": 32 * 1024,
}


def config():
    """Thresholds come from env vars so compose is the single source of truth."""
    def num(key, default):
        try:
            return float(os.environ[key])
        except (KeyError, ValueError):
            return default
    return {
        "cpu": num("CPU_THRESHOLD", 70.0),
        "mem": num("MEM_THRESHOLD", 85.0),
        "disk": num("DISK_FREE_THRESHOLD_GB", 5.0),
        "temp": num("TEMP_THRESHOLD", 75.0),
        "extra": num("EXTRA_THRESHOLD", None),  # None -> JSON null -> rule disabled
        "extraName": os.environ.get("EXTRA_NAME", "Extra metric"),
        "petName": os.environ.get("PET_NAME", "SysPet"),
    }


def read_tail(name):
    """Return the last TAIL_BYTES of a data file; b'' if missing/unreadable."""
    try:
        with open(os.path.join(DATA_DIR, name), "rb") as f:
            size = f.seek(0, os.SEEK_END)
            limit = TAIL_BYTES[name]
            if size > limit:
                f.seek(size - limit)
                f.readline()  # drop the partial first line
            else:
                f.seek(0)
            return f.read()
    except OSError:
        return b""  # startup case: the collector has not created the file yet


class Handler(SimpleHTTPRequestHandler):
    def __init__(self, *args, **kwargs):
        super().__init__(*args, directory=STATIC_DIR, **kwargs)

    def end_headers(self):
        self.send_header("Cache-Control", "no-store")
        self.send_header("X-Content-Type-Options", "nosniff")
        self.send_header("Content-Security-Policy",
                         "default-src 'self'; style-src 'self'; script-src 'self'")
        super().end_headers()

    def send_bytes(self, body, ctype):
        self.send_response(200)
        self.send_header("Content-Type", ctype)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self):
        path = self.path.split("?", 1)[0]
        if path.startswith("/data/"):
            name = path[len("/data/"):]
            if name not in TAIL_BYTES:  # also blocks ../ tricks
                return self.send_error(404)
            return self.send_bytes(read_tail(name), "text/plain; charset=utf-8")
        if path == "/config.json":
            return self.send_bytes(json.dumps(config()).encode(), "application/json")
        if path == "/report.html":  # README promises this URL
            self.send_response(302)
            self.send_header("Location", "/#report")
            self.end_headers()
            return
        return super().do_GET()


if __name__ == "__main__":
    print(f"SysPet web: port={PORT} data={DATA_DIR} static={STATIC_DIR}", flush=True)
    ThreadingHTTPServer(("0.0.0.0", PORT), Handler).serve_forever()
