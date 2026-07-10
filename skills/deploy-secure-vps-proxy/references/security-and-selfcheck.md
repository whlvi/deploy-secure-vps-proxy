# Security and self-check checklist

## What can and cannot be proven

No static configuration can prove that the GFW will never classify or block a flow. Report observable exposure and configuration defects, not “undetectable” status. A successful server-local request does not prove client-side censorship resistance.

## Server checks

Run the bundled audit and preserve a redacted copy.

- `sing-box check` succeeds for the active configuration.
- The installed version is a current stable release from the signed official repository.
- The service is enabled, active, survives a restart, and has no repeated fatal/auth/TLS errors.
- Exactly the `apple-auto` listeners exist: VLESS REALITY on TCP 443, Hysteria2 on UDP 443, AnyTLS on TCP 8443, plus TCP 80 only during ACME validation.
- No public management panel, unauthenticated SOCKS/HTTP listener, debug API, or unexpected port was introduced.
- The certificate chain validates for the configured domain/IP, private-key permissions are restrictive, and expiry is safely beyond the next renewal window.
- `certbot renew --dry-run` (or the current official equivalent) succeeds. For six-day IP certificates, verify the twice-daily timer and deploy hook that copies and reloads the renewed certificate.
- The REALITY private key never appears in client output; only the public key does.
- UUID/passwords have sufficient randomness and are unique to this VPS.
- System time is synchronized; REALITY’s time-difference protection is not defeated by clock drift.
- BBR is enabled only when supported by the current kernel. Do not apply cargo-cult TCP buffer values.
- Firewall changes are additive and limited. Confirm provider-side rules independently.
- SSH password/root-login findings are reported, not auto-fixed in the same change.

## Exposure and censorship-related checks

- Test the REALITY handshake target with TLS 1.3 from both networks and ensure its address is not the VPS.
- Compare the active port/protocol map to the declared map. Unexpected fallback responses, panels, or certificate names are findings.
- Confirm unauthenticated Hysteria2 requests return only the configured benign response and do not expose software/version details.
- Confirm TLS paths use trusted validation and do not require `skip-cert-verify`.
- Check logs for rapid repeated handshakes, scans, authentication failures, and abnormal traffic volume without enabling verbose payload logging.
- Test direct IP reputation separately. Streaming/AI HTTP codes are clues, not guarantees.

## Real-device acceptance test

Test a single sample before bulk-importing all profiles:

1. Import one primary node into the target app.
2. Verify profile parsing without ignored/unknown fields.
3. Check a public IPv4 endpoint and DNS leak endpoint through the tunnel.
4. Browse HTTPS, then test UDP-capable traffic.
5. Switch Wi-Fi to cellular and back; confirm reconnection and fallback.
6. Measure latency, packet loss, and sustained throughput more than once. Avoid one short speed-test claim.
7. Test the TCP fallback with UDP deliberately unavailable.
8. Repeat on macOS for the chosen Mac client.

Only after this sample passes should the remaining client files be imported.

## Severity

- Critical: config invalid; service down; certificate invalid; secrets exposed; open unauthenticated proxy/panel; rollback unavailable.
- High: renewal unproven; unexpected listener; host key unverified; client requires disabled TLS verification; firewall broader than planned.
- Medium: time drift; BBR unavailable; provider firewall unverified; REALITY target tested only from one side.
- Informational: egress service restrictions, speed variance, optional SSH-hardening recommendations.
