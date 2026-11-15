"""Shows or sets the build switches in data/build.json (read by the app at start).

    python3 tools/build_flags.py                 # show them
    python3 tools/build_flags.py ads=off         # no ads: every ad offer is free
    python3 tools/build_flags.py ads=on shop=classic

on/off/true/false/1/0 become booleans; anything else is kept as text.
A run can also override one switch without touching the file: --ads=off.
See App.build_value in scripts/ui/app.gd for what each switch does.
"""
import json
import pathlib
import sys

PATH = pathlib.Path(__file__).resolve().parent.parent / "data" / "build.json"
WORDS = {"on": True, "true": True, "1": True, "off": False, "false": False, "0": False}

flags = json.loads(PATH.read_text(encoding="utf-8")) if PATH.exists() else {}
for arg in sys.argv[1:]:
    key, _, value = arg.partition("=")
    if not value:
        sys.exit("expected name=value, got %r" % arg)
    flags[key] = WORDS.get(value.lower(), value)
if sys.argv[1:]:
    PATH.write_text(json.dumps(flags, ensure_ascii=False) + "\n", encoding="utf-8")
for key, value in flags.items():
    print("%s = %s" % (key, value))
