---
name: deploy-secure-vps-proxy
description: Safely plan, deploy, update, audit, troubleshoot, and generate Apple-client profiles for a self-owned VPS proxy using current stable sing-box, VLESS with REALITY, Hysteria2, AnyTLS, and trusted IP/domain certificates. Use when Codex is asked to connect to a VPS by IP with a root password or SSH key, perform a one-click proxy installation, harden or inspect a proxy node, check censorship-resistance exposure, or create compatible Loon, Quantumult X, Egern, and Surge configurations for iOS or macOS.
---

# Deploy a secure Apple-compatible VPS proxy

Make the normal user experience simple: for a fresh supported VPS, require only its public IP and root password/key. Auto-detect the OS, SSH port default, region hint, certificate identity, REALITY target, stable component versions, ports, and client syntax. Ask for extra information only when preflight finds a real conflict.

Keep the complexity inside the skill. Treat “fast”, “safe”, and “hard to classify” as testable goals, never permanent guarantees.

## Mandatory live compatibility refresh

Before every deployment, run `scripts/check_upstream_compatibility.py --format markdown`, read [references/protocols-and-clients.md](references/protocols-and-clients.md), open its primary sources live, and record the check date and relevant app/core versions. Treat the script as a change detector, not a substitute for reading the documentation. Follow current official syntax over bundled examples. Use stable releases after migration-note review; never assume that all apps support the same protocol.

As verified on 2026-07-10, the default `apple-auto` profile is:

| Path | Listener | Clients | Purpose |
|---|---|---|---|
| VLESS + REALITY + Vision | TCP 443 | Loon, Quantumult X, Egern | low-overhead primary TCP path |
| Hysteria2 + trusted IP/domain certificate | UDP 443 | Loon, Egern, Surge | fast mobile and lossy-network path |
| AnyTLS + trusted IP/domain certificate | TCP 8443 | Loon, Quantumult X, Egern, Surge | universal current-version TCP fallback |

Surge’s current manual does not list VLESS/REALITY, so do not fabricate a Surge VLESS line. Loon’s current official node documentation does list `VLESS + xtls-rprx-vision + reality`; generate it using the documented `public-key`, `short-id`, `flow`, and `sni` fields.

## Minimum inputs

Required for a fresh VPS:

- public IPv4 or IPv6;
- root password or SSH private key.

Optional:

- non-default SSH port;
- node name;
- provider-console SSH host-key fingerprint;
- ACME email;
- custom domain or REALITY SNI.

When no domain is supplied, use a publicly trusted Let’s Encrypt short-lived IP certificate. Require Certbot 5.4+ and automate renewal at least twice daily with a deploy hook that reloads sing-box. Never replace this with a self-signed certificate or standard-TLS `skip-cert-verify=true` profile.

Auto-select a REALITY target by testing a small candidate set from the user’s current network for HTTPS and TLS 1.3, then verify the chosen target again from the VPS. It must not resolve to the VPS. Stop only if no candidate passes both sides.

## Safety gates

Before mutating the VPS, show a concise plan containing:

- the IP, SSH port/user, detected OS, selected profile, and port map;
- files, packages, service units, certificate renewal timer, sysctl, and additive firewall rules to be changed;
- dated backup and rollback location;
- redacted Loon, Quantumult X, Egern, and Surge output samples.

Wait for explicit confirmation before `scripts/deploy.sh --apply`. This confirmation is required even when the user has already supplied credentials.

Handle credentials safely:

- prefer an SSH key when available;
- read a password interactively or through `SSHPASS`; never place it in a command argument, file, generated profile, or progress log;
- verify a provider fingerprint when supplied. Otherwise show the scanned fingerprint and obtain explicit first-use confirmation before `--accept-new-host-key`;
- unset password variables and remove temporary uploads after the run.

Never install a public management panel by default, pipe a fetched script into a shell, overwrite an existing proxy/web service/custom firewall, disable standard TLS verification, change SSH authentication, or claim server-local tests prove real-device success.

## Execute

### 1. Refresh and preflight

For the normal password path, invoke the wrapper with the IP and let it select `apple-auto`, IP certificate identity, and REALITY SNI:

```bash
scripts/deploy.sh --host VPS_IP --password-stdin --accept-new-host-key
```

Without `--apply`, this performs read-only preflight. Check OS support, architecture, time sync, free space, existing services, TCP 80/443/8443, UDP 443, public-IP validity, current network and VPS REALITY reachability, firewall state, and certificate feasibility.

Stop and ask only when the VPS is not fresh, ports are occupied, the provider firewall blocks ACME/proxy ports, Python is too old for current Certbot, the address is not public, or client compatibility cannot be confirmed live.

### 2. Apply after confirmation

Rerun the same command with `--apply`. The wrapper uploads the exact reviewed `scripts/remote_install.sh`; never substitute a remote one-liner. The installer:

1. creates a dated backup before mutation;
2. installs stable sing-box from its signed APT repository and verifies the minimum AnyTLS-capable version;
3. installs current stable Certbot in an isolated environment;
4. obtains a trusted IP certificate when no domain is supplied, validates renewal, and enables a twice-daily systemd renewal timer;
5. generates UUIDs, passwords, and REALITY keys on the VPS;
6. validates a candidate configuration before replacement, starts the service, and rolls back the config on failure;
7. makes only additive UFW changes when UFW is already active;
8. stores the private result with mode `0600` and downloads app-specific files into a new local mode-`0700` directory.

Enable BBR only when the running kernel advertises it. Do not add cargo-cult socket buffer settings or enable TCP Fast Open for QX REALITY, whose current official sample warns about oversized modern ClientHello behavior.

### 3. Verify and deliver

Run `scripts/audit_server.sh /etc/sing-box/config.json /etc/sing-box/certs/fullchain.pem apple-auto /etc/sing-box/client-result.json` and follow [references/security-and-selfcheck.md](references/security-and-selfcheck.md).

Verify configuration, service restart, exact listeners, trusted certificate SAN/expiry, twice-daily renewal, REALITY target, clock skew, unexpected listeners/panels, insecure fields, debug logging, private-key leakage, and provider firewall reachability.

Then import one generated profile on the actual iPhone and Mac before declaring success. Test public IP, DNS leak, HTTPS, UDP, Wi-Fi/cellular switching, TCP fallback, latency, loss, and sustained throughput. Optimize based on repeated measurements; do not promise a speed before measuring the VPS route.

## Maintenance

- Refresh app/core compatibility before every new install or update.
- Back up and read stable release/migration notes before updating.
- Rotate all credentials and regenerate client files after suspected disclosure.
- Diagnose IP blocking, port blocking, UDP suppression, certificate renewal, DNS, client parsing, and server failure separately; change one variable at a time.

## Bundled resources

- `scripts/deploy.sh`: IP/password-or-key preflight/apply wrapper, host-key handling, and local REALITY target selection.
- `scripts/check_upstream_compatibility.py`: read-only official-source reachability and protocol-marker change detector.
- `scripts/password_ssh.expect`: macOS-compatible password fallback that reads only the `SSHPASS` environment variable.
- `scripts/remote_install.sh`: Debian/Ubuntu installer with trusted IP/domain certificates, renewal, backup, validation, and rollback.
- `scripts/audit_server.sh`: read-only mode-aware security and listener audit.
- `scripts/render_client_configs.py`: current Loon, Quantumult X, Egern, Surge, and URI rendering.
- `references/protocols-and-clients.md`: live primary sources and compatibility matrix.
- `references/operations.md`: plan, authentication, backup, and rollback requirements.
- `references/security-and-selfcheck.md`: server and real-device acceptance checks.
