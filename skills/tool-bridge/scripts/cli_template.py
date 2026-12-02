#!/usr/bin/env python3
"""TOOL command line: one file, Python 3.8+ standard library only. Made with tool-bridge.

Fill the constants and COMMANDS from the tool's official API docs, and nothing else.
Windows: run it with `py -3 tool.py ...`; there, `python3` is often a Microsoft Store placeholder.
"""

import base64
import getpass
import json
import os
import re
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
from pathlib import Path

TOOL = "tool"                                  # lowercase with dashes: the skill is <TOOL>-cli
ENV_KEY = "TOOL_API_KEY"                       # this environment variable wins over the saved key
BASE_URL = "https://api.example.com/v1"        # may hold a {setting}, e.g. https://{subdomain}.example.com/api
KEY_URL = "https://example.com/settings/api"   # where the user creates the key
SETTINGS = {}                                  # extra login values, e.g. {"subdomain": "Subdomain (before .example.com)"}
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


def config_path():
    if os.name == "nt":
        root = Path(os.environ.get("APPDATA") or Path.home() / "AppData" / "Roaming")
    else:
        root = Path(os.environ.get("XDG_CONFIG_HOME") or Path.home() / ".config")
    return root / f"{TOOL}-cli" / "config.json"


CONFIG = config_path()

# Windows pipes default to a legacy code page: read and write UTF-8 instead of failing on an accent.
for stream in (sys.stdin, sys.stdout, sys.stderr):
    if hasattr(stream, "reconfigure"):
        stream.reconfigure(encoding="utf-8", errors="replace")


def fail(message, code=1):
    print(f"Error: {message}", file=sys.stderr)
    sys.exit(code)


# --- the saved key -------------------------------------------------------------------------------
# On Windows the key is encrypted with DPAPI: only this Windows account on this computer can read it back.
# Elsewhere the file is readable by its owner only.

if os.name == "nt":
    import ctypes
    from ctypes import wintypes

    class _Blob(ctypes.Structure):
        _fields_ = [("cbData", wintypes.DWORD), ("pbData", ctypes.POINTER(ctypes.c_char))]

    def _dpapi(data, encrypt):
        crypt32 = ctypes.WinDLL("crypt32", use_last_error=True)
        kernel32 = ctypes.WinDLL("kernel32", use_last_error=True)
        func = crypt32.CryptProtectData if encrypt else crypt32.CryptUnprotectData
        func.argtypes = [ctypes.POINTER(_Blob), ctypes.c_void_p, ctypes.c_void_p, ctypes.c_void_p,
                         ctypes.c_void_p, wintypes.DWORD, ctypes.POINTER(_Blob)]
        func.restype = wintypes.BOOL
        kernel32.LocalFree.argtypes = [ctypes.c_void_p]
        kernel32.LocalFree.restype = ctypes.c_void_p
        buffer = ctypes.create_string_buffer(data, len(data))
        blob_in, blob_out = _Blob(len(data), ctypes.cast(buffer, ctypes.POINTER(ctypes.c_char))), _Blob()
        if not func(ctypes.byref(blob_in), None, None, None, None, 0x1, ctypes.byref(blob_out)):  # 0x1: never show UI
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
    if cfg.get("api_key_protected"):
        try:
            return _dpapi(base64.b64decode(cfg["api_key_protected"]), False).decode("utf-8")
        except (OSError, ValueError, NameError):
            fail("the saved key cannot be read on this account: run login again")
    return cfg.get("api_key")


# --- requests ------------------------------------------------------------------------------------

def fill(template, args, cfg):
    def value(match):
        name = match.group(1)
        if name.isdigit():
            if int(name) >= len(args):
                fail(f"missing argument {int(name) + 1}")
            return urllib.parse.quote(str(args[int(name)]), safe="")
        if not cfg.get(name):
            fail(f"missing setting {name}: run login")
        return str(cfg[name])
    return re.sub(r"\{(\w+)\}", value, template)


def read_data(raw):
    try:
        if raw == "-":
            raw = sys.stdin.read()
        elif raw.startswith("@"):  # a file: no JSON quoting trouble in cmd or PowerShell
            raw = Path(raw[1:]).read_text(encoding="utf-8-sig")
        return json.dumps(json.loads(raw)).encode("utf-8")
    except OSError as error:
        fail(f"cannot read {raw[1:]}: {error.strerror}")
    except ValueError:
        fail("--data takes JSON, - (standard input) or @file.json")


def retry_wait(header, attempt):
    try:
        return min(max(float(header), 0.0), 30.0)  # Retry-After in seconds
    except (TypeError, ValueError):
        return float(min(2 ** attempt, 30))       # absent, or a date: wait 1, 2, 4... seconds


def send(method, url, data, headers):
    """One request, tried again on HTTP 429 or 503. Returns (status, body bytes, headers)."""
    for attempt in range(RETRIES + 1):
        request = urllib.request.Request(url, data=data, method=method, headers=headers)
        try:
            with urllib.request.urlopen(request, timeout=TIMEOUT) as response:
                return response.status, response.read(), response.headers
        except urllib.error.HTTPError as error:
            body = error.read()
            if error.code in (429, 503) and attempt < RETRIES:
                wait = retry_wait(error.headers.get("Retry-After"), attempt)
                print(f"HTTP {error.code}: trying again in {wait:g} s", file=sys.stderr)
                time.sleep(wait)
                continue
            return error.code, body, error.headers
        except (urllib.error.URLError, OSError) as error:
            fail(f"cannot reach {url.split('?')[0]}: {getattr(error, 'reason', error)}")


def next_page(headers, url):
    """The rel="next" URL of a Link header, only on the same host so the key never leaves it."""
    for part in (headers.get("Link") or "").split(","):
        match = re.match(r'\s*<([^>]+)>\s*;(.*)', part)
        if match and re.search(r'rel="?next"?', match.group(2)):
            target = urllib.parse.urljoin(url, match.group(1))
            if urllib.parse.urlsplit(target).netloc == urllib.parse.urlsplit(url).netloc:
                return target
    return None


def decode(body):
    text = body.decode("utf-8", errors="replace")
    try:
        return json.loads(text)
    except ValueError:
        return text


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


def show(result, stream=sys.stdout):
    if isinstance(result, str):
        print(result, file=stream)
    else:
        print(json.dumps(result, indent=2, ensure_ascii=False), file=stream)


def call(method, path, args, opts):
    cfg = load()
    key = os.environ.get(ENV_KEY) or saved_key(cfg)
    if not key:
        fail(f"no API key: run login (create one at {KEY_URL})")
    if method == "DELETE" and not opts.get("yes"):
        fail("this deletes data: add --yes once the user agreed")
    url = fill(BASE_URL, [], cfg).rstrip("/") + fill(path, args, cfg)
    if opts["query"]:
        url += ("&" if "?" in url else "?") + urllib.parse.urlencode(opts["query"])
    headers = {"Accept": "application/json", "User-Agent": f"{TOOL}-cli", **auth_headers(key)}
    data = None
    if opts.get("data") is not None:
        data = read_data(opts["data"])
        headers["Content-Type"] = "application/json"
    status, body, reply = send(method, url, data, headers)
    if not 200 <= status < 300:
        print(f"HTTP {status} on {method} {urllib.parse.urlsplit(url).path}", file=sys.stderr)
        show(decode(body), sys.stderr)
        sys.exit(1)
    result = decode(body)
    if opts.get("all") and method == "GET" and isinstance(result, list):
        pages, link = 1, next_page(reply, url)
        while link and pages < MAX_PAGES and (opts.get("limit") is None or len(result) < opts["limit"]):
            status, body, reply = send("GET", link, None, headers)
            if not 200 <= status < 300:
                print(f"HTTP {status} on page {pages + 1}", file=sys.stderr)
                show(decode(body), sys.stderr)
                sys.exit(1)
            page = decode(body)
            if not isinstance(page, list):
                break
            result.extend(page)
            pages, link = pages + 1, next_page(reply, link)
        if link and pages >= MAX_PAGES:
            print(f"(stopped after {MAX_PAGES} pages)", file=sys.stderr)
    show(shape(result, opts))
    sys.exit(0)


# --- commands ------------------------------------------------------------------------------------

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
        fail("missing " + ", ".join(missing))
    store_key(cfg, key)
    save(cfg)
    print(f"Saved in {CONFIG}", file=sys.stderr)
    method, path, _ = COMMANDS["check"]
    call(method, path, [], {"query": []})


def usage():
    rows = [("login", "Save the API key" + (" and " + ", ".join(SETTINGS) if SETTINGS else "")),
            ("logout", "Forget the saved key"),
            *((name, spec[2]) for name, spec in COMMANDS.items()),
            ("api <METHOD> <path>", "Call any endpoint of the API")]
    print(f"Usage: {Path(sys.argv[0]).name} <command> [args] [options]\n")
    for name, text in rows:
        print(f"  {name:<24} {text}")
    print("\nOptions:\n"
          "  --query k=v              add a query parameter (repeatable)\n"
          "  --data JSON|-|@file      request body; @file.json avoids quoting in cmd and PowerShell\n"
          "  --all                    follow the next pages (GET returning a list)\n"
          "  --limit N                show the first N items only\n"
          "  --fields a,b.c           keep only these keys in each item\n"
          "  --yes                    confirm a DELETE")


def parse(argv):
    args, opts = [], {"query": [], "yes": False, "all": False}
    i = 0
    while i < len(argv):
        arg = argv[i]
        i += 1
        if arg in ("-h", "--help"):
            opts["help"] = True
        elif arg in ("--yes", "--all"):
            opts[arg[2:]] = True
        elif arg.startswith("--"):
            name, equals, value = arg[2:].partition("=")
            if not equals:
                if i >= len(argv):
                    fail(f"--{name} needs a value", 2)
                value = argv[i]
                i += 1
            if name == "query":
                key, _, val = value.partition("=")
                opts["query"].append((key, val))
            elif name == "limit":
                if not value.isdigit():
                    fail("--limit takes a number", 2)
                opts["limit"] = int(value)
            elif name == "fields":
                opts["fields"] = [field.strip() for field in value.split(",") if field.strip()]
            else:
                opts[name] = value
        else:
            args.append(arg)
    return args, opts


def main():
    args, opts = parse(sys.argv[1:])
    command, rest = (args[0], args[1:]) if args else ("help", [])
    if opts.get("help") or command == "help":
        usage()
    elif command == "login":
        login(opts)
    elif command == "logout":
        if CONFIG.exists():
            CONFIG.unlink()
        print("Key forgotten.")
    elif command == "api" and len(rest) >= 2:
        call(rest[0].upper(), "/" + rest[1].lstrip("/"), rest[2:], opts)
    elif command in COMMANDS:
        method, path, _ = COMMANDS[command]
        call(method, path, rest, opts)
    else:
        usage()
        sys.exit(2)


if __name__ == "__main__":
    main()
