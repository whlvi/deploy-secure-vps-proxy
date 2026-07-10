# Contributing

Contributions are welcome when they keep the deployment small, auditable, and safe for non-expert users.

## Protocol or client changes

Every compatibility change must:

1. cite a current primary source from the client/core vendor;
2. record the tested app/core version and check date;
3. update `references/protocols-and-clients.md` and the upstream marker checker;
4. add or update renderer tests;
5. avoid inventing syntax from another client.

Community converters, subscription parsers, panels, gists, and old blog posts are not sufficient evidence on their own.

## Safety requirements

- Never commit credentials or real private result files.
- Never add `StrictHostKeyChecking=no`, `/dev/null` known-hosts, `sshpass -p`, or pipe a downloaded installer directly into a shell.
- Standard TLS profiles must validate a trusted certificate or an explicitly reviewed pinning design.
- Destructive actions require a preview, explicit confirmation, scoped backup, and tested rollback.
- Do not broaden firewall or SSH changes as a side effect of an unrelated feature.

## Validate

Run before opening a pull request:

```bash
./scripts/validate.sh
python3 skills/deploy-secure-vps-proxy/scripts/check_upstream_compatibility.py --format markdown
```
