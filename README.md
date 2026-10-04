# hw_odin_diagnostics

Redacted support reports for hw macOS applications. One report format, produced
by the app itself, by a `--diagnostics` flag, or by the standalone
[hw_diagnostics](../../hw_diagnostics) helper, so a user can hand the operator a
single file when something breaks.

## Convention

An app is diagnosable when these three agree:

- `CFBundleName` (the bundle name),
- the `hw_odin_devlog` application key it starts its journal with, and
- the `Application Support/<name>` subdirectory it writes to.

The report reads `~/Library/Application Support/<name>/devlog/app/devlog.jsonl`,
the run marker next to it, and the newest macOS crash report for the bundle. It
never opens the journal, so it works while the app is running and after a crash.

## API

```odin
Config :: struct {app_name, display_name, bundle_id, version}

report_build(config)            // the whole report as text (home redacted)
report_write_file(config, path) // build and write
report_default_path(config)     // ~/Desktop/<app_name>-diagnostics.txt
run_diagnostics(config, args)   // --out=PATH, --stdout, --reveal
copy_to_clipboard(text)
reveal_path(path)

SAFE_MODE_CRASHES               // consecutive crashes before safe mode
safe_update_count(app_name)     // call after devlog starts; returns the count
safe_clear(app_name)

App_Info :: struct {name, display, bundle_id, version, path, has_journal}
app_scan(prefix)                // installed apps whose bundle id starts with prefix
app_info_destroy(apps)
```

## Adopting it in an app

1. Pin `hw_odin_diagnostics` (and its `hw_odin_devlog` dependency) and pass
   `-collection:diagnostics=` / `-collection:devlog=` to the build.
2. Define the app's `Config` once, from the compiled version and bundle id.
3. Dispatch `--diagnostics` in `main` **before** the journal opens, so the crash
   marker survives: `if !run_diagnostics(config, os.args[2:]) {os.exit(2)}`.
4. In the app: a Diagnostics row or menu that calls `report_build` +
   `copy_to_clipboard` / `report_write_file` + `reveal_path`.
5. On a startup failure, show the reason in an `NSAlert` with a Copy button;
   keep the app-specific friendly wording in the app.
6. Gate safe mode on `safe_update_count(config.app_name) >= SAFE_MODE_CRASHES`.

The report is bounded (last failure plus context, routine directory reads
filtered out) and redacts `$HOME`. It contains no file contents, names of files
are basenames only, and nothing is uploaded.
