"""Tests skills/tool-bridge/scripts/cli_template.py against a local mock API, in throwaway folders."""
import json
import os
import shutil
import subprocess
import sys
import tempfile
import threading
import urllib.parse
from http.server import BaseHTTPRequestHandler, HTTPServer
from pathlib import Path

KIT = Path(__file__).resolve().parent.parent
work = Path(tempfile.mkdtemp(prefix="clitest-"))


class Mock(BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    busy = 0

    def reply(self, code, obj, link=None, retry_after=None):
        body = json.dumps(obj, ensure_ascii=False).encode("utf-8")
        self.send_response(code)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        if link:
            self.send_header("Link", link)
        if retry_after is not None:
            self.send_header("Retry-After", retry_after)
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
        if self.path.startswith("/v1/items"):  # 3 pages of 2 items, announced in a Link header
            page = int(dict(urllib.parse.parse_qsl(urllib.parse.urlsplit(self.path).query)).get("page", 1))
            items = [{"id": i, "name": f"item {i}", "owner": {"login": f"user{i}"}, "extra": "x" * 50}
                     for i in range(page * 2 - 1, page * 2 + 1)]
            link = f'<http://127.0.0.1:{self.server.server_address[1]}/v1/items?page={page + 1}>; rel="next"' if page < 3 else None
            return self.reply(200, items, link)
        if self.path.startswith("/v1/elsewhere"):  # the next page sits on another host: never followed
            return self.reply(200, [{"id": 1}], '<http://example.invalid/v1/elsewhere?page=2>; rel="next"')
        if self.path.startswith("/v1/wrapped"):
            return self.reply(200, {"results": [{"id": i, "name": f"n{i}"} for i in range(5)], "next_cursor": "abc"})
        if self.path.startswith("/v1/busy"):  # busy once, then fine
            Mock.busy += 1
            if Mock.busy == 1:
                return self.reply(429, {"error": "slow down"}, retry_after="0")
            return self.reply(200, {"ok": True})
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
saved = json.loads(config.read_text()) if config.exists() else {}
if os.name == "nt":
    ok("Windows: the key is saved encrypted (DPAPI), never in clear",
       "api_key_protected" in saved and "good-key" not in config.read_text(), str(saved))
else:
    ok("the key is saved in the user's config folder, owner only",
       saved.get("api_key") == "good-key" and (config.stat().st_mode & 0o077) == 0, str(saved))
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
rc, out, err = run("api", "get", "/items")
ok("without --all: the first page only", rc == 0 and [i["id"] for i in json.loads(out)] == [1, 2], out + err)
rc, out, err = run("api", "get", "/items", "--all")
ok("--all follows the Link header to the last page", rc == 0 and [i["id"] for i in json.loads(out)] == [1, 2, 3, 4, 5, 6], out + err)
rc, out, err = run("api", "get", "/items", "--all", "--limit", "3", "--fields", "id,owner.login")
ok("--limit and --fields, dotted paths included",
   rc == 0 and json.loads(out) == [{"id": 1, "owner.login": "user1"}, {"id": 2, "owner.login": "user2"},
                                   {"id": 3, "owner.login": "user3"}] and "showing 3 of 4" in err, out + err)
rc, out, err = run("api", "get", "/elsewhere", "--all")
ok("--all never follows a page on another host", rc == 0 and json.loads(out) == [{"id": 1}], out + err)
rc, out, err = run("api", "get", "/wrapped", "--limit", "2", "--fields", "id")
ok("a list inside an object is trimmed, the rest kept",
   rc == 0 and json.loads(out) == {"results": [{"id": 0}, {"id": 1}], "next_cursor": "abc"}, out + err)
rc, out, err = run("api", "get", "/busy")
ok("HTTP 429: waits as asked, then tries again", rc == 0 and json.loads(out) == {"ok": True} and "trying again" in err, out + err)
rc, out, err = run("api", "get", "/items", "--limit", "x")
ok("--limit takes a number", rc == 2, err)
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
