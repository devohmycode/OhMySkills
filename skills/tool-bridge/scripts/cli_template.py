#!/usr/bin/env python3
"""TOOL command line: one file, Python 3.8+ standard library only. Made with tool-bridge.

Fill the constants and COMMANDS from the tool's official API docs, and nothing else.
Windows: run it with `py -3 tool.py ...`; there, `python3` is often a Microsoft Store placeholder.
Several calls for one answer: write a script that uses `api` and run it with `tool.py script task.py`.
"""

import base64
import getpass
import json
import os
import re
import runpy
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
from pathlib import Path

TOOL = "tool"                                  # lowercase with dashes: the skill is <TOOL>-cli
ENV_KEY = "TOOL_API_KEY"                       # environment variable, or line of the shared key file, holding the key
BASE_URL = "https://api.example.com/v1"        # may hold a {setting}, e.g. https://{subdomain}.example.com/api
KEY_URL = "https://example.com/settings/api"   # where the user creates the key
SETTINGS = {}                                  # extra login values, e.g. {"subdomain": "Subdomain (before .example.com)"}
SPEC_URL = None                                # the official OpenAPI spec (JSON), so `ops` can list every endpoint
TIMEOUT = 30                                   # seconds per request
RETRIES = 3                                    # new tries after HTTP 429 or 503, waiting as the API asks (30 s at most)
MAX_PAGES = 50                                 # --all stops after this many pages


def auth_headers(key):
    return {"Authorization": f"Bearer {key}"}  # or {"X-API-Key": key}, as the docs say


# command: (METHOD, path, help). In a path, {0}, {1}... are the command's arguments and {name} a saved setting.
COMMANDS = {
    "check": ("GET", "/me", "Check that the key works (a cheap read)"),
    # "contacts:list": ("GET", "/contacts", "List contacts (--all for every page)"),
    # "contacts:get": ("GET", "/contacts/{0}", "One contact: contacts:get <id>"),
    # "contacts:create": ("POST", "/contacts", "Create a contact: --data @contact.json"),
}


def config_root():
    if os.name == "nt":
        return Path(os.environ.get("APPDATA") or Path.home() / "AppData" / "Roaming")
    return Path(os.environ.get("XDG_CONFIG_HOME") or Path.home() / ".config")


CONFIG = config_root() / f"{TOOL}-cli" / "config.json"
SPEC_INDEX = CONFIG.parent / "spec-index.json"
# One key file shared by every command line of the kit: <VAR>=<key> lines, edited by the user.
SHARED_ENV = Path(os.environ.get("OHMYSKILLS_ENV_FILE") or config_root() / "ohmyskills" / ".env")
ENTROPY = f"ohmyskills:{TOOL}".encode("utf-8")  # mixed into the Windows encryption: only this tool reads its key back

# Windows pipes default to a legacy code page: read and write UTF-8 instead of failing on an accent.
for stream in (sys.stdin, sys.stdout, sys.stderr):
    if hasattr(stream, "reconfigure"):
        stream.reconfigure(encoding="utf-8", errors="replace")


class ToolError(Exception):
    """A problem found before or around the request: missing key, argument or setting."""


class ApiError(ToolError):
    """The API answered with an HTTP error. `status` and `body` (Python data) say what it was."""

    def __init__(self, status, body, where):
        self.status, self.body = status, body
        super().__init__(f"HTTP {status} on {where}")


# --- the key -------------------------------------------------------------------------------------
# Looked for in this order: the environment variable; the key saved by `login` (encrypted with DPAPI on
# Windows, so only this Windows account on this computer reads it back; owner-only file elsewhere); the
# shared key file, in clear, which the user keeps for every tool of the kit.

if os.name == "nt":
    import ctypes
    from ctypes import wintypes

    class _Blob(ctypes.Structure):
        _fields_ = [("cbData", wintypes.DWORD), ("pbData", ctypes.POINTER(ctypes.c_char))]

    def _blob(data):
        buffer = ctypes.create_string_buffer(data, len(data))
        return _Blob(len(data), ctypes.cast(buffer, ctypes.POINTER(ctypes.c_char))), buffer

    def _dpapi(data, encrypt, entropy=ENTROPY):
        crypt32 = ctypes.WinDLL("crypt32", use_last_error=True)
        kernel32 = ctypes.WinDLL("kernel32", use_last_error=True)
        func = crypt32.CryptProtectData if encrypt else crypt32.CryptUnprotectData
        func.argtypes = [ctypes.POINTER(_Blob), ctypes.c_void_p, ctypes.POINTER(_Blob), ctypes.c_void_p,
                         ctypes.c_void_p, wintypes.DWORD, ctypes.POINTER(_Blob)]
        func.restype = wintypes.BOOL
        kernel32.LocalFree.argtypes = [ctypes.c_void_p]
        kernel32.LocalFree.restype = ctypes.c_void_p
        blob_in, _keep = _blob(data)
        extra, _keep_extra = _blob(entropy) if entropy else (None, None)
        blob_out = _Blob()
        if not func(ctypes.byref(blob_in), None, ctypes.byref(extra) if extra else None, None, None, 0x1,
                    ctypes.byref(blob_out)):  # 0x1: never show a window
            raise OSError(ctypes.get_last_error(), "Windows could not " + ("protect" if encrypt else "read") + " the key")
        try:
            return ctypes.string_at(blob_out.pbData, blob_out.cbData)
        finally:
            kernel32.LocalFree(ctypes.cast(blob_out.pbData, ctypes.c_void_p))


def load():
    try:
        return json.loads(CONFIG.read_text(encoding="utf-8"))
    except FileNotFoundError:
        return {}


def save(cfg):
    CONFIG.parent.mkdir(parents=True, exist_ok=True)
    fd = os.open(CONFIG, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)  # readable by the owner only
    with os.fdopen(fd, "w", encoding="utf-8") as f:
        json.dump(cfg, f, indent=2)


def store_key(cfg, key):
    cfg.pop("api_key", None)
    cfg.pop("api_key_protected", None)
    if os.name == "nt":
        try:
            cfg["api_key_protected"] = base64.b64encode(_dpapi(key.encode("utf-8"), True)).decode("ascii")
            return
        except OSError as error:
            print(f"Warning: {error.strerror}; the key is saved unencrypted", file=sys.stderr)
    cfg["api_key"] = key


def saved_key(cfg):
    blob = cfg.get("api_key_protected")
    if not blob:
        return cfg.get("api_key")
    if os.name != "nt":
        raise ToolError("the saved key was encrypted on Windows: run login again")
    raw = base64.b64decode(blob)
    try:
        return _dpapi(raw, False).decode("utf-8")
    except OSError:
        pass
    try:  # saved by an earlier version, without the extra secret: read it, then protect it again
        key = _dpapi(raw, False, entropy=None).decode("utf-8")
    except OSError:
        raise ToolError("the saved key cannot be read on this account: run login again")
    store_key(cfg, key)
    save(cfg)
    return key


def read_env_file(path):
    """The NAME=value lines of a .env file (comments, `export` and quotes allowed); {} when it is missing."""
    values = {}
    try:
        text = Path(path).read_text(encoding="utf-8-sig")
    except OSError:
        return values
    for line in text.splitlines():
        line = line.strip()
        if not line or line.startswith("#") or "=" not in line:
            continue
        name, _, value = line.partition("=")
        name, value = name.strip(), value.strip()
        if name.startswith("export "):
            name = name[7:].strip()
        if len(value) >= 2 and value[0] == value[-1] and value[0] in "\"'":
            value = value[1:-1]
        elif " #" in value:
            value = value.split(" #", 1)[0].rstrip()
        values[name] = value
    return values


def find_key(cfg):
    """(key, where it was found), or (None, None)."""
    if os.environ.get(ENV_KEY):
        return os.environ[ENV_KEY], f"the {ENV_KEY} environment variable"
    key = saved_key(cfg)
    if key:
        return key, f"the key saved by login in {CONFIG}"
    key = read_env_file(SHARED_ENV).get(ENV_KEY)
    if key:
        return key, f"{ENV_KEY} in {SHARED_ENV}"
    return None, None


# --- requests ------------------------------------------------------------------------------------

def fill(template, args, cfg):
    def value(match):
        name = match.group(1)
        if name.isdigit():
            if int(name) >= len(args):
                raise ToolError(f"missing argument {int(name) + 1}")
            return urllib.parse.quote(str(args[int(name)]), safe="")
        if not cfg.get(name):
            raise ToolError(f"missing setting {name}: run login")
        return str(cfg[name])
    return re.sub(r"\{(\w+)\}", value, template)


def build(method, path, args=(), query=None, data=None):
    """(url, headers, body bytes, key) of a request, without sending it."""
    cfg = load()
    key, _ = find_key(cfg)
    url = fill(BASE_URL, [], cfg).rstrip("/") + fill(path, list(args), cfg)
    pairs = list(query.items()) if isinstance(query, dict) else list(query or [])
    pairs = [(name, value) for name, value in pairs if value is not None]
    if pairs:
        url += ("&" if "?" in url else "?") + urllib.parse.urlencode(pairs, doseq=True)
    headers = {"Accept": "application/json", "User-Agent": f"{TOOL}-cli"}
    if key:
        headers.update(auth_headers(key))
    body = None
    if data is not None:
        body = json.dumps(data).encode("utf-8")
        headers["Content-Type"] = "application/json"
    return url, headers, body, key


def retry_wait(header, attempt):
    try:
        return min(max(float(header), 0.0), 30.0)  # Retry-After in seconds
    except (TypeError, ValueError):
        return float(min(2 ** attempt, 30))       # absent, or a date: wait 1, 2, 4... seconds


def send(method, url, body, headers):
    """One request, tried again on HTTP 429 or 503. Returns (status, body bytes, headers)."""
    for attempt in range(RETRIES + 1):
        req = urllib.request.Request(url, data=body, method=method, headers=headers)
        try:
            with urllib.request.urlopen(req, timeout=TIMEOUT) as response:
                return response.status, response.read(), response.headers
        except urllib.error.HTTPError as error:
            raw = error.read()
            if error.code in (429, 503) and attempt < RETRIES:
                wait = retry_wait(error.headers.get("Retry-After"), attempt)
                print(f"HTTP {error.code}: trying again in {wait:g} s", file=sys.stderr)
                time.sleep(wait)
                continue
            return error.code, raw, error.headers
        except (urllib.error.URLError, OSError) as error:
            raise ToolError(f"cannot reach {url.split('?')[0]}: {getattr(error, 'reason', error)}")


def next_page(headers, url):
    """The rel="next" URL of a Link header, only on the same host so the key never leaves it."""
    for part in (headers.get("Link") or "").split(","):
        match = re.match(r'\s*<([^>]+)>\s*;(.*)', part)
        if match and re.search(r'rel="?next"?', match.group(2)):
            target = urllib.parse.urljoin(url, match.group(1))
            if urllib.parse.urlsplit(target).netloc == urllib.parse.urlsplit(url).netloc:
                return target
    return None


def decode(raw):
    text = raw.decode("utf-8", errors="replace")
    try:
        return json.loads(text)
    except ValueError:
        return text


def request(method, path, args=(), query=None, data=None, all_pages=False, confirm=False, max_items=None):
    """Calls the API and returns its answer as Python data (text when it is not JSON).

    args fill {0}, {1}... in the path; query is a dict or (name, value) pairs; data is sent as JSON.
    all_pages follows the next pages of a list (max_items stops earlier). A DELETE needs confirm=True.
    Raises ApiError on an HTTP error, ToolError on a local problem.
    """
    method = method.upper()
    if method == "DELETE" and not confirm:
        raise ToolError("this deletes data: add --yes (confirm=True in a script) once the user agreed")
    url, headers, body, key = build(method, path, args, query, data)
    if not key:
        raise ToolError(f"no API key: run login, or add {ENV_KEY}=<key> to {SHARED_ENV} (create a key at {KEY_URL})")
    where = f"{method} {urllib.parse.urlsplit(url).path}"
    status, raw, reply = send(method, url, body, headers)
    if not 200 <= status < 300:
        raise ApiError(status, decode(raw), where)
    result = decode(raw)
    if all_pages and method == "GET" and isinstance(result, list):
        pages, link = 1, next_page(reply, url)
        while link and pages < MAX_PAGES and (max_items is None or len(result) < max_items):
            status, raw, reply = send("GET", link, None, headers)
            if not 200 <= status < 300:
                raise ApiError(status, decode(raw), f"page {pages + 1} of {where}")
            page = decode(raw)
            if not isinstance(page, list):
                break
            result.extend(page)
            pages, link = pages + 1, next_page(reply, link)
        if link and pages >= MAX_PAGES:
            print(f"(stopped after {MAX_PAGES} pages)", file=sys.stderr)
    return result


class Api:
    """What a script run by `script` gets as `api`. Each call returns Python data and raises ApiError."""

    def request(self, method, path, *args, query=None, data=None, all_pages=False, confirm=False):
        return request(method, path, args, query, data, all_pages, confirm)

    def get(self, path, *args, **query):
        return request("GET", path, args, query)

    def all(self, path, *args, **query):
        """Every page of a list announced in a Link header."""
        return request("GET", path, args, query, all_pages=True)

    def post(self, path, data=None, *args, **query):
        return request("POST", path, args, query, data)

    def put(self, path, data=None, *args, **query):
        return request("PUT", path, args, query, data)

    def patch(self, path, data=None, *args, **query):
        return request("PATCH", path, args, query, data)

    def delete(self, path, *args, confirm=False, **query):
        return request("DELETE", path, args, query, confirm=confirm)

    def command(self, name, *args, data=None, all_pages=False, confirm=False, **query):
        """One of the named commands of this tool, as on the command line."""
        if name not in COMMANDS:
            raise ToolError(f"unknown command {name}: {', '.join(COMMANDS)}")
        method, path, _ = COMMANDS[name]
        return request(method, path, args, query, data, all_pages, confirm)


api = Api()


# --- endpoints from the OpenAPI spec -------------------------------------------------------------

def _deref(spec, node, depth=0):
    while isinstance(node, dict) and "$ref" in node and depth < 20:
        target = spec
        for part in node["$ref"].lstrip("#/").split("/"):
            part = part.replace("~1", "/").replace("~0", "~")
            target = target.get(part, {}) if isinstance(target, dict) else {}
        node, depth = target, depth + 1
    return node if isinstance(node, dict) else {}


def _fields(spec, schema):
    """(property names, required names) of an object schema, allOf parts merged."""
    schema = _deref(spec, schema)
    names, required = list(schema.get("properties") or {}), set(schema.get("required") or [])
    for part in schema.get("allOf") or []:
        more, more_required = _fields(spec, part)
        names += [name for name in more if name not in names]
        required |= more_required
    return names, required


def index_spec(spec):
    """One entry per endpoint: m (method), p (path), s (summary), q (query parameters), b (body, * = required)."""
    entries = []
    for path, item in (spec.get("paths") or {}).items():
        item = _deref(spec, item)
        shared = item.get("parameters") or []
        for method in ("get", "post", "put", "patch", "delete"):
            op = item.get(method)
            if not isinstance(op, dict):
                continue
            params = [_deref(spec, p) for p in shared + (op.get("parameters") or [])]
            query = sorted({p["name"] for p in params if p.get("in") == "query" and p.get("name")})
            schema = {}
            content = _deref(spec, op.get("requestBody") or {}).get("content") or {}
            if content:
                media = content.get("application/json") or next(iter(content.values()))
                schema = (media or {}).get("schema") or {}
            for p in params:  # Swagger 2.0 puts the body among the parameters
                if p.get("in") == "body":
                    schema = p.get("schema") or {}
            names, required = _fields(spec, schema)
            entries.append({"m": method.upper(), "p": path,
                            "s": " ".join((op.get("summary") or op.get("operationId") or "").split()),
                            "q": query, "b": [n + ("*" if n in required else "") for n in names]})
    return entries


def load_index(refresh=False):
    if not SPEC_URL:
        raise ToolError("this tool has no SPEC_URL: use its commands, or api <METHOD> <path> from its docs")
    if SPEC_INDEX.exists() and not refresh:
        return json.loads(SPEC_INDEX.read_text(encoding="utf-8"))
    req = urllib.request.Request(SPEC_URL, headers={"User-Agent": f"{TOOL}-cli"})
    try:
        with urllib.request.urlopen(req, timeout=60) as response:
            text = response.read().decode("utf-8")
    except (urllib.error.URLError, OSError) as error:
        raise ToolError(f"cannot read the spec at {SPEC_URL}: {getattr(error, 'reason', error)}")
    try:
        spec = json.loads(text)
    except ValueError:
        try:
            import yaml  # a YAML spec needs PyYAML
        except ImportError:
            raise ToolError("the spec is YAML: point SPEC_URL to its JSON version, or install PyYAML")
        spec = yaml.safe_load(text)
    entries = index_spec(spec)
    SPEC_INDEX.parent.mkdir(parents=True, exist_ok=True)
    SPEC_INDEX.write_text(json.dumps(entries), encoding="utf-8")
    return entries


def ops(words, opts):
    entries = load_index(opts.get("refresh"))
    words = [word.lower() for word in words]
    hits = [e for e in entries if all(w in f"{e['m']} {e['p']} {e['s']}".lower() for w in words)]
    limit = opts.get("limit") or 40
    for e in hits[:limit]:
        parts = [f"{e['m']:<6} {e['p']}", e["s"]]
        if e["q"]:
            parts.append("query: " + ", ".join(e["q"]))
        if e["b"]:
            parts.append("body: " + ", ".join(e["b"]))
        print(" | ".join(part for part in parts if part))
    if len(hits) > limit:
        print(f"({len(hits) - limit} more: add words, or --limit)", file=sys.stderr)
    if not hits:
        print("no endpoint matches: try fewer words", file=sys.stderr)


# --- output --------------------------------------------------------------------------------------

def pick(item, fields):
    if not isinstance(item, dict):
        return item
    kept = {}
    for path in fields:
        value, found = item, True
        for key in path.split("."):  # owner.login reaches inside nested objects
            if isinstance(value, dict) and key in value:
                value = value[key]
            else:
                found = False
                break
        if found:
            kept[path] = value
    return kept


def shape(result, opts):
    """--limit keeps the first items of the list, --fields keeps chosen keys: less to read for the agent."""
    limit, fields = opts.get("limit"), opts.get("fields")
    holder, items = None, result
    if isinstance(result, dict):
        lists = [key for key, value in result.items() if isinstance(value, list)]
        if len(lists) == 1:  # {"results": [...], "next": ...}: work on the list, keep the rest
            holder, items = lists[0], result[lists[0]]
    if isinstance(items, list):
        if limit is not None and len(items) > limit:
            print(f"(showing {limit} of {len(items)} items)", file=sys.stderr)
            items = items[:limit]
        if fields:
            items = [pick(item, fields) for item in items]
        return dict(result, **{holder: items}) if holder is not None else items
    return pick(result, fields) if fields else result


def clip(value, size):
    """--max-chars: every text longer than size is cut, saying how much was left out."""
    if isinstance(value, str) and len(value) > size:
        return value[:size] + f"... (+{len(value) - size} characters)"
    if isinstance(value, list):
        return [clip(item, size) for item in value]
    if isinstance(value, dict):
        return {key: clip(item, size) for key, item in value.items()}
    return value


def render(result):
    return result if isinstance(result, str) else json.dumps(result, indent=2, ensure_ascii=False)


def show(result, stream=sys.stdout):
    print(render(result), file=stream)


def output(result, opts):
    result = shape(result, opts)
    if opts.get("max_chars"):
        result = clip(result, opts["max_chars"])
    text = render(result)
    if opts.get("out"):  # the answer goes to a file; the conversation only gets its path
        path = Path(opts["out"]).resolve()
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(text + "\n", encoding="utf-8")
        count = f", {len(result)} items" if isinstance(result, list) else ""
        print(f"written {path} ({len(text)} characters{count})")
    else:
        print(text)


def dry_run(method, path, args, opts):
    url, headers, body, key = build(method, path, args, opts["query"], opts.get("data"))

    def mask(text):
        return text.replace(key, "***") if key else text
    print(f"{method} {mask(url)}" + ("   (then every next page)" if opts.get("all") else ""))
    for name, value in headers.items():
        print(f"{name}: {mask(value)}")
    if body:
        print("\n" + body.decode("utf-8"))
    if not key:
        print(f"(no key found yet: login, or {ENV_KEY} in {SHARED_ENV})", file=sys.stderr)


def run_cli(method, path, args, opts):
    if opts.get("dry_run"):
        dry_run(method, path, args, opts)
        return
    result = request(method, path, args, opts["query"], opts.get("data"), opts.get("all"),
                     opts.get("yes"), opts.get("limit"))
    output(result, opts)


# --- commands ------------------------------------------------------------------------------------

def read_data(raw):
    try:
        if raw == "-":
            raw = sys.stdin.read()
        elif raw.startswith("@"):  # a file: no JSON quoting trouble in cmd or PowerShell
            raw = Path(raw[1:]).read_text(encoding="utf-8-sig")
        return json.loads(raw)
    except OSError as error:
        raise ToolError(f"cannot read {raw[1:]}: {error.strerror}")
    except ValueError:
        raise ToolError("--data takes JSON, - (standard input) or @file.json")


def login(opts):
    cfg = load()
    if sys.stdin.isatty():
        print(f"Create a key here: {KEY_URL}")
        key = getpass.getpass("API key (hidden): ")
    else:
        key = sys.stdin.readline()  # printf '%s' "$KEY" | tool.py login
    key = key.strip()
    for name, question in SETTINGS.items():
        cfg[name] = opts.get(name) or (input(f"{question}: ").strip() if sys.stdin.isatty() else cfg.get(name))
    missing = [name for name in SETTINGS if not cfg.get(name)] + ([] if key else ["key"])
    if missing:
        raise ToolError("missing " + ", ".join(missing))
    store_key(cfg, key)
    save(cfg)
    print(f"Saved in {CONFIG}", file=sys.stderr)
    method, path, _ = COMMANDS["check"]
    run_cli(method, path, [], {"query": []})


def auth():
    key, where = find_key(load())
    print(f"key: {'found in ' + where if key else 'none yet: run login, or add ' + ENV_KEY + '=<key> to the shared key file'}")
    print(f"shared key file: {SHARED_ENV} ({'exists' if SHARED_ENV.exists() else 'not created'})")


def run_script(rest):
    """Runs a Python script with `api` (and `args`, ApiError, ToolError) ready: it prints only the answer."""
    if not rest:
        raise ToolError("script needs a file, or - to read the script from standard input")
    target, extra = rest[0], rest[1:]
    scope = {"api": api, "args": extra, "ApiError": ApiError, "ToolError": ToolError}
    if target == "-":
        exec(compile(sys.stdin.read(), "<stdin>", "exec"), dict(scope, __name__="__main__"))
    else:
        runpy.run_path(target, init_globals=scope, run_name="__main__")


def usage():
    rows = [("login", "Save the API key" + (" and " + ", ".join(SETTINGS) if SETTINGS else "")),
            ("logout", "Forget the saved key"),
            ("auth", "Where the key comes from (never prints it)"),
            *((name, spec[2]) for name, spec in COMMANDS.items()),
            ("api <METHOD> <path>", "Call any endpoint of the API")]
    if SPEC_URL:
        rows.append(("ops [words]", "List the endpoints of the API whose method, path or summary hold every word"))
    rows.append(("script <file.py|-> [args]", "Run a script that uses `api` and prints only the answer"))
    print(f"Usage: {Path(sys.argv[0]).name} <command> [args] [options]\n")
    for name, text in rows:
        print(f"  {name:<26} {text}")
    print("\nOptions:\n"
          "  --query k=v              add a query parameter (repeatable)\n"
          "  --data JSON|-|@file      request body; @file.json avoids quoting in cmd and PowerShell\n"
          "  --all                    follow the next pages (GET returning a list)\n"
          "  --limit N                show the first N items only\n"
          "  --fields a,b.c           keep only these keys in each item\n"
          "  --max-chars N            cut every text longer than N characters\n"
          "  --out FILE               write the answer to FILE and print only its path\n"
          "  --dry-run                show the request, key hidden, without sending it\n"
          "  --refresh                ops: download the spec again\n"
          "  --yes                    confirm a DELETE\n"
          f"\nKey: {ENV_KEY}, else the key saved by login, else {ENV_KEY}=<key> in {SHARED_ENV}")


def parse(argv):
    args, opts = [], {"query": [], "yes": False, "all": False}
    flags = {"--yes": "yes", "--all": "all", "--dry-run": "dry_run", "--refresh": "refresh"}
    i = 0
    while i < len(argv):
        arg = argv[i]
        i += 1
        if arg in ("-h", "--help"):
            opts["help"] = True
        elif arg in flags:
            opts[flags[arg]] = True
        elif arg.startswith("--"):
            name, equals, value = arg[2:].partition("=")
            if not equals:
                if i >= len(argv):
                    raise ToolError(f"--{name} needs a value")
                value = argv[i]
                i += 1
            if name == "query":
                key, _, val = value.partition("=")
                opts["query"].append((key, val))
            elif name in ("limit", "max-chars"):
                if not value.isdigit():
                    raise ToolError(f"--{name} takes a number")
                opts[name.replace("-", "_")] = int(value)
            elif name == "fields":
                opts["fields"] = [field.strip() for field in value.split(",") if field.strip()]
            else:
                opts[name] = value
        else:
            args.append(arg)
    return args, opts


def main():
    try:
        args, opts = parse(sys.argv[1:])
    except ToolError as error:
        print(f"Error: {error}", file=sys.stderr)
        sys.exit(2)
    command, rest = (args[0], args[1:]) if args else ("help", [])
    try:
        if "data" in opts:
            opts["data"] = read_data(opts["data"])
        if opts.get("help") or command == "help":
            usage()
        elif command == "login":
            login(opts)
        elif command == "logout":
            if CONFIG.exists():
                CONFIG.unlink()
            print("Key forgotten.")
        elif command == "auth":
            auth()
        elif command == "ops":
            ops(rest, opts)
        elif command == "script":
            run_script(rest)
        elif command == "api" and len(rest) >= 2:
            run_cli(rest[0].upper(), "/" + rest[1].lstrip("/"), rest[2:], opts)
        elif command in COMMANDS:
            method, path, _ = COMMANDS[command]
            run_cli(method, path, rest, opts)
        else:
            usage()
            sys.exit(2)
    except ApiError as error:
        print(error, file=sys.stderr)
        show(error.body, sys.stderr)
        sys.exit(1)
    except ToolError as error:
        print(f"Error: {error}", file=sys.stderr)
        sys.exit(1)


if __name__ == "__main__":
    main()
