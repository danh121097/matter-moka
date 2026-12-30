# Security

Please do not write about a weakness in a public issue. Use **Report a vulnerability** on the Security page of this repository, and say how to repeat it. Leave out real tokens, passwords and messages.

Only the latest version gets fixes.

## What the app promises

- The session is encrypted with a key of the Secure Enclave. Passwords and codes are sent once and never kept.
- Messages and files on the Mac can be read by this user of the Mac only. They are not encrypted by themselves; FileVault protects a lost Mac.
- A message never makes the app open, run or download a program. Links open in the browser, and only on a click.
- Nothing is counted or reported. The one request to another site than your server is the picture of a link preview, when the server has no image proxy.

More is in [architecture](docs/architecture.md#data-on-the-mac).
