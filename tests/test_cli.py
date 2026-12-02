"""Tests skills/tool-bridge/scripts/cli_template.py against a local mock API, in throwaway folders."""
import base64
import importlib.util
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
SPEC = {
    "openapi": "3.0.0",
    "paths": {
        "/contacts": {
            "get": {"summary": "List contacts", "parameters": [{"$ref": "#/components/parameters/Limit"}]},
            "post": {"summary": "Create a contact", "requestBody": {"content": {"application/json": {
                "schema": {"$ref": "#/components/schemas/NewContact"}}}}},
        },
        "/contacts/{id}": {
            "parameters": [{"name": "id", "in": "path", "required": True}],
            "get": {"summary": "Get a contact"},
            "delete": {"operationId": "deleteContact"},
        },
        "/invoices": {"get": {"summary": "List invoices"}},
    },
    "components": {
        "parameters": {"Limit": {"name": "limit", "in": "query"}},
        "schemas": {"NewContact": {"allOf": [
            {"type": "object", "required": ["email"], "properties": {"email": {}}},
            {"properties": {"name": {}}}]}},
    },
}


class Mock(BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    busy = 0
    deletes = 0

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
        if self.path == "/openapi.json":  # public, like most specs
            return self.reply(200, SPEC)
        if self.path.startswith("/v1/contacts") and self.command == "DELETE":
            Mock.deletes += 1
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
src = src.replace("SPEC_URL = None", f'SPEC_URL = "http://127.0.0.1:{server.server_address[1]}/openapi.json"')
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

# endpoints from the OpenAPI spec
rc, out, err = run("ops")
ok("ops lists every endpoint of the spec", rc == 0 and len(out.strip().splitlines()) == 5, out + err)
rc, out, err = run("ops", "contact")
ok("ops filters by words", rc == 0 and len(out.strip().splitlines()) == 4 and "invoices" not in out, out + err)
ok("ops shows query parameters ($ref) and body fields (allOf, * = required)",
   "GET    /contacts | List contacts | query: limit" in out
   and "POST   /contacts | Create a contact | body: email*, name" in out and "deleteContact" in out, out)
ok("ops keeps the index for later calls", (work / "config" / "mocktool-cli" / "spec-index.json").exists())
rc, out, err = run("ops", "nothing-like-this")
ok("ops says when nothing matches", rc == 0 and "no endpoint matches" in err, out + err)

# less to read: --out, --max-chars, --dry-run
target = work / "answers" / "items.json"
rc, out, err = run("api", "get", "/items", "--all", "--out", str(target))
ok("--out writes the answer to a file and prints only its path",
   rc == 0 and out.startswith("written ") and "6 items" in out and "item 1" not in out
   and len(json.loads(target.read_text(encoding="utf-8"))) == 6, out + err)
rc, out, err = run("api", "get", "/items", "--max-chars", "5")
ok("--max-chars cuts long texts", rc == 0 and json.loads(out)[0]["extra"] == "xxxxx... (+45 characters)", out + err)
before = Mock.deletes
rc, out, err = run("api", "delete", "/contacts/1", "--dry-run")
ok("--dry-run shows the request, key hidden, and sends nothing",
   rc == 0 and "DELETE http://127.0.0.1:" in out and "Authorization: Bearer ***" in out
   and "good-key" not in out and Mock.deletes == before, out + err)

# the key: login (DPAPI with the tool's own secret on Windows), then the shared key file
if os.name == "nt":
    spec_obj = importlib.util.spec_from_file_location("mocktool", cli)
    module = importlib.util.module_from_spec(spec_obj)
    spec_obj.loader.exec_module(module)
    legacy = base64.b64encode(module._dpapi(b"good-key", True, entropy=None)).decode("ascii")
    config.write_text(json.dumps({"api_key_protected": legacy}), encoding="utf-8")
    rc, out, err = run("check")
    ok("a key saved without the extra secret is still read, then protected again",
       rc == 0 and json.loads(config.read_text())["api_key_protected"] != legacy, out + err)
    try:
        module._dpapi(base64.b64decode(json.loads(config.read_text())["api_key_protected"]), False, entropy=None)
        readable_without = True
    except OSError:
        readable_without = False
    ok("the saved key needs the tool's own secret", not readable_without)
rc, out, err = run("logout")
ok("logout forgets the key", rc == 0 and not config.exists(), out + err)
shared = work / "config" / "ohmyskills" / ".env"
rc, out, err = run("check")
ok("no key anywhere: says where to put one", rc == 1 and str(shared) in err, err)
shared.parent.mkdir(parents=True, exist_ok=True)
shared.write_text('# keys for every tool\nexport TOOL_API_KEY="good-key"  \nOTHER=1 # comment\n', encoding="utf-8")
rc, out, err = run("check")
ok("the shared key file of the kit is read", rc == 0, out + err)
rc, out, err = run("auth")
ok("auth says where the key comes from, never the key", rc == 0 and "ohmyskills" in out and "good-key" not in out, out + err)
other = work / "elsewhere.env"
other.write_text("TOOL_API_KEY=bad-key\n", encoding="utf-8")
env["OHMYSKILLS_ENV_FILE"] = str(other)
rc, out, err = run("check")
ok("OHMYSKILLS_ENV_FILE points to another key file", rc == 1 and "HTTP 401" in err, err)
env.pop("OHMYSKILLS_ENV_FILE")

# several calls, one short answer: script
task = work / "task.py"
task.write_text('items = api.all("/items")\nprint(len(items), items[-1]["owner"]["login"], args)\n', encoding="utf-8")
rc, out, err = run("script", str(task), "a", "b")
ok("script runs with api and args, and prints only its answer", rc == 0 and out.strip() == "6 user6 ['a', 'b']", out + err)
rc, out, err = run("script", "-", stdin=b'print(api.command("contacts:get", "z z")["path"])\n')
ok("script - reads the script from standard input; commands keep quoting", rc == 0 and out.strip() == "/v1/contacts/z%20z", out + err)
rc, out, err = run("script", "-", stdin=b'api.delete("/contacts/{0}", 1)\n')
ok("a script cannot delete without confirm=True", rc == 1 and "confirm=True" in err, out + err)
rc, out, err = run("script", "-", stdin=b'try:\n    api.get("/nope")\nexcept ApiError as e:\n    print(e.status)\n')
ok("a script can catch ApiError", rc == 0 and out.strip() == "404", out + err)
rc, out, err = run("script", "-", stdin=b'api.get("/nope")\n')
ok("an uncaught ApiError ends the script with the HTTP error", rc == 1 and "HTTP 404 on GET /v1/nope" in err, out + err)

server.shutdown()
shutil.rmtree(work, ignore_errors=True)
failed = results.count(False)
print(f"== cli_template.py: {len(results) - failed} passed, {failed} failed")
sys.exit(1 if failed else 0)
