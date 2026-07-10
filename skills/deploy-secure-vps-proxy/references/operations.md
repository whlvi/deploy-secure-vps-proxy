# Deployment operations

## Confirmation plan template

Before applying, present this mapping with actual non-secret values:

| Item | Planned value |
|---|---|
| VPS / SSH port / user | `203.0.113.10 / 22 / root` |
| SSH host-key verification | provider fingerprint or explicitly accepted TOFU |
| OS scope | supported Debian/Ubuntu release |
| TCP 443 | VLESS + REALITY |
| UDP 443 | Hysteria2 + trusted IP/domain certificate |
| TCP 8443 | AnyTLS + trusted IP/domain certificate |
| TCP 80 | ACME issuance/renewal only |
| Certificate identity | public IPv4/IPv6 by default; optional domain |
| Package source | signed stable sing-box repository |
| Files changed | `/etc/sing-box/config.json`, cert copy/hook, sysctl drop-in, optional firewall additions |
| Backup | `/var/backups/deploy-secure-vps-proxy/<timestamp>` |
| Local outputs | new private result directory, mode `0700`; files mode `0600` |

State whether a cloud firewall/security group must also be changed. The installer cannot infer or safely alter provider-side rules.

For `apple-auto`, use VLESS REALITY TCP 443, Hysteria2 UDP 443, and AnyTLS TCP 8443. The result renderer uses the selected mode and never emits unsupported protocol lines for a client.

## Redacted output sample

Show samples before deployment without real secrets:

```text
# Quantumult X (example only)
vless=203.0.113.10:443, method=none, password=<UUID>, obfs=over-tls, obfs-host=<REALITY_SNI>, reality-base64-pubkey=<PUBLIC_KEY>, reality-hex-shortid=<SHORT_ID>, vless-flow=xtls-rprx-vision, fast-open=false, udp-relay=true, tag=<NODE>-Reality
```

```text
# Loon (example only)
<NODE>-Reality = VLESS,203.0.113.10,443,"<UUID>",transport=tcp,flow=xtls-rprx-vision,public-key="<PUBLIC_KEY>",short-id=<SHORT_ID>,udp=true,over-tls=true,sni=<REALITY_SNI>,skip-cert-verify=true
```

```yaml
# Egern fragment (example only)
- hysteria2:
    name: "<NODE>-HY2"
    server: "203.0.113.10"
    port: 443
    auth: "<PASSWORD>"
    skip_tls_verify: false
```

```ini
# Surge fragment (example only)
<NODE>-HY2 = hysteria2, 203.0.113.10, 443, password=<PASSWORD>, skip-cert-verify=false
```

## Authentication handling

- Key: use `--identity /absolute/path/to/key`; do not copy the private key.
- Password: read it interactively into `SSHPASS`, then use `sshpass -e` or the bundled macOS `expect` fallback; unset it immediately after the run. Never use `sshpass -p` or write the password to a file.
- Host key: pass the provider-console value with `--host-key-fingerprint`; the wrapper obtains the key, compares the fingerprint, and then uses a temporary strict known-hosts file. `--accept-new-host-key` is an explicit TOFU downgrade, not identity verification.

## Preflight stop conditions

Stop and revise the plan when any of these is true:

- TCP 80/443/8443 or UDP 443 is occupied by an unplanned service;
- an existing sing-box/Xray/3x-ui installation is present and ownership is unclear;
- the machine is not a supported Debian/Ubuntu system with systemd;
- time is unsynchronized;
- the address is not a public IP, a supplied domain does not route to the VPS, or ACME cannot validate control;
- a custom nftables/firewalld policy would be overwritten;
- disk space or package integrity checks fail;
- REALITY target tests disagree between local and VPS networks.

## Backups and rollback

The remote installer must copy existing owned files into a dated backup directory before mutation and record installed packages/version and firewall state. On failure after configuration replacement, restore the previous config and service state automatically.

For a manual rollback, inspect the installer’s `rollback.txt` in the dated backup. Do not delete the backup until client end-to-end tests pass. Rolling back the proxy must not roll back unrelated OS files or firewall rules.

## Existing servers

If the VPS already hosts a website, VPN, proxy, mail service, or custom firewall, do not use the default one-click path. Build a coexistence plan first. In particular, certificate HTTP-01 renewal, TCP 443 ownership, and UDP 443 ownership must be resolved explicitly.
