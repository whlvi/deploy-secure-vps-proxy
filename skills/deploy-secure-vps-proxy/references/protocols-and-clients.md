# Protocol and Apple-client compatibility

## Mandatory live-update gate

Open these primary sources before every deployment. Record the date, client/core versions, relevant syntax, deprecations, and certificate behavior. Stable releases are the default.

- sing-box signed package repository: <https://sing-box.sagernet.org/installation/package-manager/>
- sing-box releases and migrations: <https://github.com/SagerNet/sing-box/releases> and <https://sing-box.sagernet.org/migration/>
- sing-box VLESS, Hysteria2, AnyTLS, and TLS/REALITY: <https://sing-box.sagernet.org/configuration/inbound/vless/>, <https://sing-box.sagernet.org/configuration/inbound/hysteria2/>, <https://sing-box.sagernet.org/configuration/inbound/anytls/>, <https://sing-box.sagernet.org/configuration/shared/tls/>
- Quantumult X official sample: <https://github.com/crossutility/Quantumult-X/blob/master/sample.conf>
- Loon current node documentation: <https://nsloon.app/docs/Node/>
- Egern current proxy documentation: <https://egernapp.com/docs/configuration/proxies/>
- Surge current proxy policy documentation: <https://manual.nssurge.com/policy/proxy.html>
- Hysteria2 documentation: <https://v2.hysteria.network/>
- Let’s Encrypt IP certificate availability: <https://letsencrypt.org/2026/01/15/6day-and-ip-general-availability.html>
- Certbot IP certificate procedure: <https://letsencrypt.org/2026/03/11/shorter-certs-certbot>

Do not use panels, community converters, gists, or old blog posts as compatibility authority.

## Verified snapshot: 2026-07-10

This snapshot is a starting point only; refresh it live.

| Client evidence | VLESS + REALITY + Vision | Hysteria2 | AnyTLS | Default output |
|---|---:|---:|---:|---|
| Quantumult X official sample 1.5.5 build 914 | Yes | Not confirmed | Yes, standard TLS and REALITY examples | REALITY + AnyTLS |
| Loon current docs | Yes, explicit format | Yes | Yes, Build 945+ | REALITY + Hysteria2 + AnyTLS |
| Egern current docs / release history | Yes | Yes | Yes | REALITY + Hysteria2 + AnyTLS |
| Surge current manual | Not listed | Yes, iOS 5.8+/Mac 5.4+ | Yes, iOS 5.17+/Mac 6.4.3+ | Hysteria2 + AnyTLS |

Do not emit VLESS/REALITY for Surge until the current Surge manual documents it. Do not emit Hysteria2 for Quantumult X until its current official sample documents it.

## Selection rules

- Default to `apple-auto`: VLESS REALITY TCP 443, Hysteria2 UDP 443, and AnyTLS TCP 8443.
- Use VLESS REALITY as the low-overhead TCP primary on Loon, Quantumult X, and Egern.
- Use Hysteria2 for mobile/lossy networks on Loon, Egern, and Surge. UDP may be blocked; keep AnyTLS as TCP fallback.
- Use AnyTLS as the current-version universal TCP fallback for all four clients. It requires sing-box 1.12+.
- Use a publicly trusted certificate for Hysteria2/AnyTLS. With only an IP, obtain a Let’s Encrypt short-lived IP certificate using Certbot 5.4+ and renew at least twice daily.
- Never emit standard-TLS `skip-cert-verify=true` or `insecure=1`. Loon’s official REALITY example includes `skip-cert-verify=true`; in that one REALITY-specific line, server authentication is supplied by the REALITY public key and short ID rather than an unverified plain TLS endpoint.
- Keep QX REALITY `fast-open=false` because its current official sample warns that modern iOS ClientHello size prevents successful TCP Fast Open.
- Do not set guessed Hysteria2 bandwidth values. Measure the route first; incorrect Brutal bandwidth can reduce stability.
- Do not add TUIC, Shadowsocks 2022, Trojan, XHTTP, or other protocols unless a live client-specific need remains after the default three paths.

## REALITY target rules

Select the target live rather than using a permanent allow/block list. Require:

1. direct reachability from the user’s current network and the VPS;
2. a successful TLS 1.3 handshake and valid matching certificate;
3. a stable hostname that is not the VPS and does not resolve to it;
4. consistent behavior on port 443;
5. a fresh recheck immediately before apply.

Record the chosen target and evidence. A VPS-only test cannot prove reachability from the user’s current network.
