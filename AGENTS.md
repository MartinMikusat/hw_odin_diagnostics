# hw_odin_diagnostics

Run `./test.sh` for verification. The report format, the app convention and the
adoption steps are in [README.md](README.md).

- Root package: redacted support reports, the headless `--diagnostics` path, the
  crash counter that gates safe mode, and app discovery by bundle-id prefix.
- macOS only: it reads `Info.plist` through Foundation and the devlog through
  `devlog:.`, passed as `-collection:devlog=`.
