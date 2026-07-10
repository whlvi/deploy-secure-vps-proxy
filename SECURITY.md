# Security policy

## Report privately

Use GitHub Private Vulnerability Reporting / Security Advisories for vulnerabilities. Do not open a public issue for credential exposure, command injection, certificate bypass, privilege escalation, unsafe rollback, or remote-code execution.

Never include any of the following in a report:

- root/SSH passwords;
- private SSH keys;
- real UUIDs, REALITY private keys, AnyTLS/Hysteria2 passwords;
- complete private client-result files or subscription URLs;
- unredacted provider account details.

Replace them with `<REDACTED>` and use documentation IP ranges such as `203.0.113.10`.

## Security guarantees and limits

The project aims to prevent accidental credential disclosure, unsafe host-key handling, unverified standard TLS, public management panels, unreviewed overwrite, and destructive rollback. It cannot guarantee availability against censorship, a clean VPS provider, trustworthy routing, or a particular speed.

Only the latest `main` branch is supported until versioned releases are established.
