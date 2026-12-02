#!/usr/bin/env python3
"""TOOL command line: one file, Python 3.8+ standard library only. Made with tool-bridge.

Fill the constants and COMMANDS from the tool's official API docs, and nothing else.
Windows: run it with `py -3 tool.py ...`; there, `python3` is often a Microsoft Store placeholder.
"""

import getpass
import json
import os
import re
import sys
import urllib.error
import urllib.parse
import urllib.request
from pathlib import Path

TOOL = "tool"                                  # lowercase with dashes: the skill is <TOOL>-cli
ENV_KEY = "TOOL_API_KEY"                       # this environment variable wins over the saved key
BASE_URL = "https://api.example.com/v1"        # may hold a {setting}, e.g. https://{subdomain}.example.com/api
KEY_URL = "https://example.com/settings/api"   # where the user creates the key
SETTINGS = {}                                  # extra login values, e.g. {"subdomain": "Subdomain (before .example.com)"}
TIMEOUT = 30                                   # seconds


def auth_headers(key):
    return {"Authorization": f"Bearer {key}"}  # or {"X-API-Key": key}, as the docs say


# command: (METHOD, path, help). In a path, {0}, {1}... are the command's arguments and {name} a saved setting.
COMMANDS = {
    "check": ("GET", "/me", "Check that the key works (a cheap read)"),
    # "contacts:list": ("GET", "/contacts", "List contacts"),
    # "contacts:get": ("GET", "/contacts/{0}", "One contact: contacts:get <id>"),
    # "contacts:create": ("POST", "/contacts", "Create a contact: --data @contact.json"),
}


def config_path():
    if os.name == "nt":  # %APPDATA% is private to the Windows user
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


def call(method, path, args, opts):
    cfg = load()
    key = os.environ.get(ENV_KEY) or cfg.get("api_key")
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
    request = urllib.request.Request(url, data=data, method=method, headers=headers)
    try:
        with urllib.request.urlopen(request, timeout=TIMEOUT) as response:
            body, ok = response.read(), True
    except urllib.error.HTTPError as error:
        body, ok = error.read(), False
        print(f"HTTP {error.code} on {method} {path}", file=sys.stderr)
    except (urllib.error.URLError, OSError) as error:
        fail(f"cannot reach {url.split('?')[0]}: {getattr(error, 'reason', error)}")
    text = body.decode("utf-8", errors="replace")
    try:
        text = json.dumps(json.loads(text), indent=2, ensure_ascii=False)
    except ValueError:
        pass
    print(text, file=sys.stdout if ok else sys.stderr)
    sys.exit(0 if ok else 1)


def login(opts):
    cfg = load()
    if sys.stdin.isatty():
        print(f"Create a key here: {KEY_URL}")
        key = getpass.getpass("API key (hidden): ")
    else:
        key = sys.stdin.readline()  # printf '%s' "$KEY" | tool.py login
    cfg["api_key"] = key.strip()
    for name, question in SETTINGS.items():
        cfg[name] = opts.get(name) or (input(f"{question}: ").strip() if sys.stdin.isatty() else cfg.get(name))
    missing = [name for name in ("api_key", *SETTINGS) if not cfg.get(name)]
    if missing:
        fail("missing " + ", ".join(missing))
    save(cfg)
    print(f"Saved in {CONFIG}", file=sys.stderr)
    method, path, _ = COMMANDS["check"]
    call(method, path, [], {"query": []})


def usage():
    rows = [("login", "Save the API key" + (" and " + ", ".join(SETTINGS) if SETTINGS else "")),
            ("logout", "Forget the saved key"),
            *((name, spec[2]) for name, spec in COMMANDS.items()),
            ("api <METHOD> <path>", "Call any endpoint of the API")]
    print(f"Usage: {Path(sys.argv[0]).name} <command> [args] [--query k=v] [--data JSON|-|@file.json] [--yes]\n")
    for name, text in rows:
        print(f"  {name:<24} {text}")


def parse(argv):
    args, opts = [], {"query": [], "yes": False}
    i = 0
    while i < len(argv):
        arg = argv[i]
        i += 1
        if arg in ("-h", "--help"):
            opts["help"] = True
        elif arg == "--yes":
            opts["yes"] = True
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
