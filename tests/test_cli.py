"""Tests skills/tool-bridge/scripts/cli_template.py against a local mock API, in throwaway folders."""
import json
import os
import shutil
import subprocess
import sys
import tempfile
import threading
from http.server import BaseHTTPRequestHandler, HTTPServer
from pathlib import Path

KIT = Path(__file__).resolve().parent.parent
work = Path(tempfile.mkdtemp(prefix="clitest-"))


class Mock(BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def reply(self, code, obj):
        body = json.dumps(obj, ensure_ascii=False).encode("utf-8")
        self.send_response(code)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def handle_any(self):
        size = int(self.headers.get("Content-Length") or 0)
        data = self.rfile.read(size).decode("utf-8") if size else None
        if self.headers.get("Authorization") != "Bearer good-key":
            return self.reply(401, {"error": "bad key"})
        if self.path.startswith("/v1/me"):
            return self.reply(200, {"name": "Élodie ✓"})
        if self.path.startswith("/v1/contacts"):
            return self.reply(200, {"path": self.path, "body": json.loads(data) if data else None})
        return self.reply(404, {"error": "nope"})

    do_GET = do_POST = do_DELETE = handle_any


server = HTTPServer(("127.0.0.1", 0), Mock)
threading.Thread(target=server.serve_forever, daemon=True).start()

src = (KIT / "skills/tool-bridge/scripts/cli_template.py").read_text(encoding="utf-8")
src = src.replace('TOOL = "tool"', 'TOOL = "mocktool"')
src = src.replace('"https://api.example.com/v1"', f'"http://127.0.0.1:{server.server_address[1]}/v1"')
src = src.replace('    # "contacts:get"', '    "contacts:get"').replace('    # "contacts:create"', '    "contacts:create"')
cli = work / "mocktool.py"
cli.write_text(src, encoding="utf-8")
env = dict(os.environ, APPDATA=str(work / "config"), XDG_CONFIG_HOME=str(work / "config"))
env.pop("TOOL_API_KEY", None)
results = []


def run(*args, stdin=None):
    p = subprocess.run([sys.executable, str(cli), *args], input=stdin, capture_output=True, env=env)
    return p.returncode, p.stdout.decode("utf-8"), p.stderr.decode("utf-8")


def ok(name, cond, detail=""):
    results.append(cond)
    print(("PASS " if cond else "FAIL ") + name)
    if not cond and detail:
        print("     " + detail.strip().replace("\n", "\n     "))


print("== cli_template.py")
rc, out, err = run()
ok("help lists the commands", rc == 0 and "contacts:get" in out and "login" in out, out + err)
rc, out, err = run("check")
ok("no key: a clear error", rc == 1 and "no API key" in err, err)
rc, out, err = run("login", stdin=b"bad-key\n")
ok("bad key: login reports HTTP 401", rc == 1 and "HTTP 401" in err, err)
rc, out, err = run("login", stdin=b"good-key\n")
ok("good key: login checks it, prints UTF-8", rc == 0 and "Élodie ✓" in out, out + err)
config = work / "config" / "mocktool-cli" / "config.json"
ok("the key is saved in the user's config folder", config.exists() and json.loads(config.read_text())["api_key"] == "good-key")
rc, out, err = run("contacts:get", "a b/c")
ok("arguments are URL-quoted", rc == 0 and "/v1/contacts/a%20b%2Fc" in out, out + err)
rc, out, err = run("contacts:get")
ok("a missing argument is reported", rc == 1 and "missing argument 1" in err, err)
body = work / "body.json"
body.write_text('﻿{"email": "é@x.fr"}', encoding="utf-8")  # with a BOM, as Notepad or PowerShell write it
rc, out, err = run("contacts:create", "--data", f"@{body}")
ok("--data @file, with a BOM and an accent", rc == 0 and '"email": "é@x.fr"' in out, out + err)
rc, out, err = run("contacts:create", "--data", "-", stdin='{"n": "ü"}'.encode("utf-8"))
ok("--data - reads UTF-8 from standard input", rc == 0 and '"n": "ü"' in out, out + err)
rc, out, err = run("contacts:create", "--data", "{bad")
ok("bad JSON is refused", rc == 1 and "--data takes JSON" in err, err)
rc, out, err = run("api", "get", "/contacts", "--query", "q=a b", "--query=limit=2")
ok("api reaches any endpoint, with --query", rc == 0 and "/v1/contacts?q=a+b&limit=2" in out, out + err)
rc, out, err = run("api", "delete", "/contacts/1")
ok("DELETE needs --yes", rc == 1 and "--yes" in err, err)
rc, out, err = run("api", "delete", "/contacts/1", "--yes")
ok("DELETE with --yes", rc == 0, out + err)
rc, out, err = run("nope")
ok("an unknown command shows the usage, exit 2", rc == 2 and "Usage:" in out, out + err)
env["TOOL_API_KEY"] = "bad-key"
rc, out, err = run("check")
ok("the environment variable wins over the saved key", rc == 1 and "HTTP 401" in err, err)
env.pop("TOOL_API_KEY")
rc, out, err = run("logout")
ok("logout forgets the key", rc == 0 and not config.exists(), out + err)

server.shutdown()
shutil.rmtree(work, ignore_errors=True)
failed = results.count(False)
print(f"== cli_template.py: {len(results) - failed} passed, {failed} failed")
sys.exit(1 if failed else 0)
