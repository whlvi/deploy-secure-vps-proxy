#!/usr/bin/env python3
"""Check official upstream documents for expected client protocol markers.

This is a change detector, not a substitute for reading current official docs.
It stores hashes and marker results, never full upstream content or credentials.
"""

from __future__ import annotations

import argparse
import datetime as dt
import hashlib
import json
import ssl
import sys
import urllib.error
import urllib.request
from pathlib import Path


SOURCES = [
    {
        "client": "Quantumult X",
        "url": "https://raw.githubusercontent.com/crossutility/Quantumult-X/master/sample.conf",
        "markers": ["reality-base64-pubkey", "vless-flow=xtls-rprx-vision", "anytls="],
    },
    {
        "client": "Loon",
        "url": "https://nsloon.app/docs/Node/",
        "markers": ["xtls-rprx-vision", "public-key", "AnyTLS"],
    },
    {
        "client": "Egern",
        "url": "https://egernapp.com/docs/configuration/proxies/",
        "markers": ["Vless", "Hysteria2", "AnyTLS", "reality"],
    },
    {
        "client": "Surge",
        "url": "https://manual.nssurge.com/policy/proxy.html",
        "markers": ["Hysteria 2", "AnyTLS"],
    },
    {
        "client": "sing-box",
        "url": "https://sing-box.sagernet.org/installation/package-manager/",
        "markers": ["deb.sagernet.org", "Signed-By", "sing-box"],
    },
    {
        "client": "Let's Encrypt",
        "url": "https://letsencrypt.org/2026/03/11/shorter-certs-certbot",
        "markers": ["--ip-address", "5.4 or higher", "shortlived"],
    },
]


def fetch(source: dict, timeout: int) -> dict:
    request = urllib.request.Request(
        source["url"],
        headers={"User-Agent": "deploy-secure-vps-proxy-compatibility-check/1"},
    )
    result = {
        "client": source["client"],
        "url": source["url"],
        "ok": False,
        "status": None,
        "bytes": 0,
        "sha256": None,
        "missing_markers": [],
        "error": None,
    }
    try:
        with urllib.request.urlopen(request, timeout=timeout, context=ssl.create_default_context()) as response:
            body = response.read(2_000_000)
            text = body.decode(response.headers.get_content_charset() or "utf-8", errors="replace")
            result["status"] = getattr(response, "status", 200)
            result["bytes"] = len(body)
            result["sha256"] = hashlib.sha256(body).hexdigest()
            result["missing_markers"] = [marker for marker in source["markers"] if marker.casefold() not in text.casefold()]
            result["ok"] = result["status"] == 200 and not result["missing_markers"]
    except (urllib.error.URLError, TimeoutError, OSError) as exc:
        result["error"] = str(exc)
    return result


def as_markdown(report: dict) -> str:
    lines = [
        "# Upstream compatibility check",
        "",
        f"Checked: `{report['checked_at']}`",
        "",
        "| Source | HTTP | Markers | Result |",
        "|---|---:|---|---|",
    ]
    for item in report["sources"]:
        missing = ", ".join(item["missing_markers"]) or "all present"
        result = "PASS" if item["ok"] else f"FAIL: {item['error'] or missing}"
        lines.append(f"| {item['client']} | {item['status'] or '-'} | {missing} | {result} |")
    lines += ["", "This report detects upstream changes; read the current official pages before deployment.", ""]
    return "\n".join(lines)


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--format", choices=("json", "markdown"), default="json")
    parser.add_argument("--output", type=Path)
    parser.add_argument("--timeout", type=int, default=15)
    parser.add_argument("--soft-fail", action="store_true")
    args = parser.parse_args()
    results = [fetch(source, args.timeout) for source in SOURCES]
    report = {
        "schema": 1,
        "checked_at": dt.datetime.now(dt.timezone.utc).replace(microsecond=0).isoformat(),
        "ok": all(item["ok"] for item in results),
        "sources": results,
    }
    content = json.dumps(report, ensure_ascii=False, indent=2) + "\n" if args.format == "json" else as_markdown(report)
    if args.output:
        args.output.parent.mkdir(parents=True, exist_ok=True)
        args.output.write_text(content, encoding="utf-8")
    else:
        sys.stdout.write(content)
    return 0 if report["ok"] or args.soft_fail else 1


if __name__ == "__main__":
    raise SystemExit(main())
