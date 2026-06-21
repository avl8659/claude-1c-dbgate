#!/usr/bin/env python3
"""Call the 1C HTTP service (extension LLM_DB_GATE) and print JSON.

Cross-platform (Windows / macOS / Linux), Python 3 standard library only —
no pip installs required.

Reads connection settings from config.json located next to the skill root
(../config.json relative to this script), or from --config.

Examples:
  python3 query-1c.py --ping
  python3 query-1c.py "ВЫБРАТЬ ПЕРВЫЕ 5 Наименование ИЗ Справочник.Валюты"
  python3 query-1c.py -q "ВЫБРАТЬ ... ГДЕ Дата >= &Дата" \
      --params '{"Дата": {"_date": "2024-01-01T00:00:00"}}' --limit 100
"""
import argparse
import base64
import json
import os
import sys
import urllib.error
import urllib.request


CONFIG_HINT = (
    "Fill config.json (copy config.example.json). Required fields:\n"
    "  baseUrl    http://<host>/<publication>/hs/claude  (server host/IP + publication name)\n"
    "  authToken  X-Auth-Token; must match ОжидаемыйТокен() in the extension module\n"
    "  user       1C user (HTTP Basic auth)\n"
    "  password   1C password"
)


def load_config(path):
    if not os.path.exists(path):
        sys.exit("config.json not found at %s.\n%s" % (path, CONFIG_HINT))
    with open(path, encoding="utf-8") as f:
        cfg = json.load(f)
    blob = json.dumps(cfg, ensure_ascii=False)
    if "<" in blob or "REPLACE_WITH" in blob:
        sys.exit(
            "config.json at %s still has placeholders — connection is not configured.\n%s"
            % (path, CONFIG_HINT)
        )
    return cfg


def call(cfg, endpoint, payload=None):
    url = cfg["baseUrl"].rstrip("/") + endpoint
    headers = {"X-Auth-Token": cfg.get("authToken", "")}
    user = cfg.get("user")
    if user:
        creds = "%s:%s" % (user, cfg.get("password", ""))
        headers["Authorization"] = "Basic " + base64.b64encode(
            creds.encode("utf-8")
        ).decode("ascii")
    data = None
    if payload is not None:
        data = json.dumps(payload, ensure_ascii=False).encode("utf-8")
        headers["Content-Type"] = "application/json; charset=utf-8"
    req = urllib.request.Request(
        url, data=data, headers=headers, method="POST" if data else "GET"
    )
    try:
        with urllib.request.urlopen(req, timeout=60) as resp:
            return resp.read().decode("utf-8")
    except urllib.error.HTTPError as e:
        body = e.read().decode("utf-8", "replace")
        sys.exit("HTTP %s: %s" % (e.code, body))
    except urllib.error.URLError as e:
        sys.exit("Connection error: %s" % e.reason)


def main():
    here = os.path.dirname(os.path.abspath(__file__))
    default_cfg = os.path.normpath(os.path.join(here, "..", "config.json"))

    p = argparse.ArgumentParser(description="Query a 1C database via LLM_DB_GATE.")
    p.add_argument("query", nargs="?", help="1C query-language text")
    p.add_argument("-q", "--query", dest="query_opt", help="same as positional query")
    p.add_argument("--ping", action="store_true", help="connectivity / DB identity check")
    p.add_argument("--params", help="query parameters as a JSON object string")
    p.add_argument("--limit", type=int, default=1000, help="max rows (default 1000)")
    p.add_argument("--config", default=default_cfg, help="path to config.json")
    a = p.parse_args()

    cfg = load_config(a.config)

    if a.ping:
        out = call(cfg, "/ping")
    else:
        q = a.query_opt or a.query
        if not q:
            sys.exit("Provide a query text (positional or -q) or use --ping.")
        body = {"query": q, "limit": a.limit}
        if a.params:
            body["params"] = json.loads(a.params)
        out = call(cfg, "/query", body)

    try:
        print(json.dumps(json.loads(out), ensure_ascii=False, indent=2))
    except ValueError:
        print(out)


if __name__ == "__main__":
    main()
