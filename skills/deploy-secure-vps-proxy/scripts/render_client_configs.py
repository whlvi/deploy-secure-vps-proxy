#!/usr/bin/env python3
"""Render verified app-specific snippets from a private deployment result."""

from __future__ import annotations

import argparse
import ipaddress
import json
import os
import re
import sys
import urllib.parse
from pathlib import Path


BASE_REQUIRED = {"schema", "node_name", "server", "mode", "tls_name"}
MODES = {"apple-auto", "balanced", "tcp-only", "minimal-universal"}


def load_result(path: Path) -> dict:
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError) as exc:
        raise SystemExit(f"cannot read deployment result: {exc}") from exc
    missing = sorted(BASE_REQUIRED - data.keys())
    if missing:
        raise SystemExit(f"deployment result is missing: {', '.join(missing)}")
    return data


def validate(data: dict) -> None:
    if data["schema"] != 1:
        raise SystemExit("unsupported deployment result schema")
    mode = str(data["mode"])
    if mode not in MODES:
        raise SystemExit(f"unsupported mode: {mode}")
    required = set(BASE_REQUIRED)
    if mode in {"apple-auto", "balanced", "tcp-only"}:
        required |= {"uuid", "reality_public_key", "reality_short_id", "reality_sni", "reality_port"}
    if mode in {"apple-auto", "balanced"}:
        required |= {"hysteria2_password", "hysteria2_port"}
    if mode == "apple-auto":
        required |= {"anytls_password", "anytls_port"}
    else:
        required |= {"trojan_password", "trojan_port"}
    missing = sorted(required - data.keys())
    if missing:
        raise SystemExit(f"deployment result is missing for {mode}: {', '.join(missing)}")
    for field, value in data.items():
        if isinstance(value, str) and any(ch in value for ch in "\r\n\x00"):
            raise SystemExit(f"unsafe character in {field}")
    server = str(data["server"])
    try:
        ipaddress.ip_address(server)
    except ValueError:
        if not re.fullmatch(r"(?=.{1,253}$)[A-Za-z0-9.-]+", server):
            raise SystemExit("invalid server address")
    for field in ("reality_port", "hysteria2_port", "anytls_port", "trojan_port"):
        if field in data and not 1 <= int(data[field]) <= 65535:
            raise SystemExit(f"invalid port: {field}")
    if "uuid" in data and not re.fullmatch(r"[0-9a-fA-F-]{36}", str(data["uuid"])):
        raise SystemExit("invalid UUID")
    if "reality_short_id" in data and not re.fullmatch(r"[0-9a-fA-F]{1,16}", str(data["reality_short_id"])):
        raise SystemExit("invalid REALITY short ID")


def safe_name(value: str) -> str:
    return re.sub(r"[^0-9A-Za-z._\-\u4e00-\u9fff]+", "-", value).strip("-") or "VPS"


def yaml_string(value: object) -> str:
    return json.dumps(str(value), ensure_ascii=False)


def uri_host(server: str) -> str:
    try:
        if ipaddress.ip_address(server).version == 6:
            return f"[{server}]"
    except ValueError:
        pass
    return server


def render(data: dict) -> dict[str, str]:
    n = safe_name(str(data["node_name"]))
    s = str(data["server"])
    su = uri_host(s)
    tls = str(data["tls_name"])
    mode = str(data["mode"])
    qx = ["# Quantumult X [server_local]"]
    loon = ["# Loon [Proxy]"]
    egern = ["# Egern Profile.yaml proxies fragment", "proxies:"]
    surge = ["# Surge [Proxy]", "[Proxy]"]
    uris: list[str] = []

    if mode in {"apple-auto", "balanced", "tcp-only"}:
        rp = int(data["reality_port"])
        uid = str(data["uuid"])
        pub = str(data["reality_public_key"])
        sid = str(data["reality_short_id"])
        sni = str(data["reality_sni"])
        qx += [
            "# Primary TCP path: VLESS + REALITY + Vision.",
            f"vless={s}:{rp}, method=none, password={uid}, obfs=over-tls, obfs-host={sni}, "
            f"reality-base64-pubkey={pub}, reality-hex-shortid={sid}, vless-flow=xtls-rprx-vision, "
            f"fast-open=false, udp-relay=true, tag={n}-Reality",
        ]
        # Loon's official REALITY example includes skip-cert-verify=true. In
        # this line server authentication is provided by REALITY public-key and
        # short-id matching; standard TLS nodes below keep X.509 verification.
        loon += [
            "# Primary TCP path: VLESS + REALITY + Vision.",
            f'{n}-Reality = VLESS,{s},{rp},"{uid}",transport=tcp,flow=xtls-rprx-vision,'
            f'public-key="{pub}",short-id={sid},udp=true,over-tls=true,sni={sni},skip-cert-verify=true',
        ]
        egern += [
            "  - vless:",
            f"      name: {yaml_string(n + '-Reality')}",
            f"      server: {yaml_string(s)}",
            f"      port: {rp}",
            f"      user_id: {yaml_string(uid)}",
            "      flow: xtls-rprx-vision",
            "      tfo: false",
            "      udp_relay: true",
            "      transport:",
            "        tls:",
            f"          sni: {yaml_string(sni)}",
            "          reality:",
            f"            public_key: {yaml_string(pub)}",
            f"            short_id: {yaml_string(sid)}",
        ]
        uris.append(
            f"vless://{uid}@{su}:{rp}?"
            + urllib.parse.urlencode({
                "type": "tcp", "encryption": "none", "security": "reality", "pbk": pub,
                "fp": "chrome", "sni": sni, "sid": sid, "spx": "/", "flow": "xtls-rprx-vision",
            })
            + f"#{urllib.parse.quote(n + '-Reality', safe='')}"
        )

    if mode in {"apple-auto", "balanced"}:
        hp = int(data["hysteria2_port"])
        hy = str(data["hysteria2_password"])
        loon += [
            "# Fast mobile/weak-network path: Hysteria2.",
            f'{n}-HY2 = Hysteria2,{s},{hp},"{hy}",skip-cert-verify=false,sni={tls},udp=true,fast-open=false',
        ]
        egern += [
            "  - hysteria2:",
            f"      name: {yaml_string(n + '-HY2')}",
            f"      server: {yaml_string(s)}",
            f"      port: {hp}",
            f"      auth: {yaml_string(hy)}",
            f"      sni: {yaml_string(tls)}",
            "      skip_tls_verify: false",
        ]
        surge += [
            "# Fast mobile/weak-network path: Hysteria2.",
            f"{n}-HY2 = hysteria2, {s}, {hp}, password={hy}, sni={tls}, skip-cert-verify=false",
        ]
        uris.append(
            f"hysteria2://{urllib.parse.quote(hy, safe='')}@{su}:{hp}?"
            f"sni={urllib.parse.quote(tls, safe='')}&insecure=0#{urllib.parse.quote(n + '-HY2', safe='')}"
        )

    if mode == "apple-auto":
        ap = int(data["anytls_port"])
        password = str(data["anytls_password"])
        qx += [
            "# Universal TCP fallback: AnyTLS with a publicly trusted IP/domain certificate.",
            f"anytls={s}:{ap}, password={password}, over-tls=true, tls-host={tls}, tls-verification=true, "
            f"fast-open=false, udp-relay=true, tag={n}-AnyTLS",
        ]
        loon += [
            "# Universal TCP fallback: AnyTLS.",
            f'{n}-AnyTLS = AnyTLS,{s},{ap},"{password}",skip-cert-verify=false,sni={tls},udp=true,block-quic=false',
        ]
        egern += [
            "  - anytls:",
            f"      name: {yaml_string(n + '-AnyTLS')}",
            f"      server: {yaml_string(s)}",
            f"      port: {ap}",
            f"      password: {yaml_string(password)}",
            f"      sni: {yaml_string(tls)}",
            "      tfo: false",
            "      udp_relay: true",
        ]
        surge += [
            "# Universal TCP fallback: AnyTLS.",
            f"{n}-AnyTLS = anytls, {s}, {ap}, password={password}, sni={tls}, skip-cert-verify=false, reuse=true",
        ]
    else:
        tp = int(data["trojan_port"])
        password = str(data["trojan_password"])
        qx.append(
            f"trojan={s}:{tp}, password={password}, over-tls=true, tls-host={tls}, tls-verification=true, "
            f"fast-open=false, udp-relay=true, tag={n}-Trojan"
        )
        loon.append(
            f'{n}-Trojan = trojan,{s},{tp},"{password}",skip-cert-verify=false,sni={tls},udp=true,fast-open=false'
        )
        egern += [
            "  - trojan:",
            f"      name: {yaml_string(n + '-Trojan')}",
            f"      server: {yaml_string(s)}",
            f"      port: {tp}",
            f"      sni: {yaml_string(tls)}",
            f"      password: {yaml_string(password)}",
            "      tfo: false",
            "      udp_relay: true",
            "      skip_tls_verify: false",
        ]
        surge.append(
            f"{n}-Trojan = trojan, {s}, {tp}, password={password}, sni={tls}, skip-cert-verify=false, udp-relay=true"
        )
        uris.append(
            f"trojan://{urllib.parse.quote(password, safe='')}@{su}:{tp}?"
            f"security=tls&sni={urllib.parse.quote(tls, safe='')}&allowInsecure=0#"
            f"{urllib.parse.quote(n + '-Trojan', safe='')}"
        )

    return {
        "quantumult-x.snippet": "\n".join(qx) + "\n",
        "loon.conf": "\n".join(loon) + "\n",
        "egern.yaml": "\n".join(egern) + "\n",
        "surge.conf": "\n".join(surge) + "\n",
        "share-uris.txt": "\n".join(uris) + "\n",
    }


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("result", type=Path, help="private deployment result JSON")
    parser.add_argument("--output-dir", type=Path, required=True)
    args = parser.parse_args()
    data = load_result(args.result)
    validate(data)
    args.output_dir.mkdir(parents=True, exist_ok=True, mode=0o700)
    os.chmod(args.output_dir, 0o700)
    for name, content in render(data).items():
        target = args.output_dir / name
        target.write_text(content, encoding="utf-8")
        os.chmod(target, 0o600)
        print(target)
    return 0


if __name__ == "__main__":
    sys.exit(main())
