# Sesame DVR License Keys

This directory stores only public license verification keys.

Do not commit the matching private signing key. Keep it outside git, for example in an offline key vault or a restricted operator home directory, and use it only to sign `license.json` files.

`sesame-dvr-license-public-keys.json` is the runtime keyring. Add new public
keys there before switching the license server to sign with a new `keyId`.
Old keys can stay in the keyring with `revokedAt` once all licenses/leases
signed by that key must stop being accepted.
