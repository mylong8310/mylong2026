# Official artifacts (local verification cache)

Run `../mgmt/download.sh` to fetch the VERSION.lock-pinned tarball from
GitHub Releases and verify its SHA256 against the trusted digest.

The binary archives themselves are gitignored; only `*.sha256` records are kept.
