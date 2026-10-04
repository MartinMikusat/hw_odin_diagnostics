package diagnostics

import "core:os"
import "core:strings"
import "core:testing"

TEST_ROOT :: "/tmp/hw_odin_diagnostics-test"

@(test)
report_redact_removes_the_home_directory :: proc(t: ^testing.T) {
	text := "path /Users/martin/Library and /Users/martin"
	redacted := report_redact(text, "/Users/martin", context.temp_allocator)
	testing.expect_value(t, redacted, "path ~/Library and ~")
	testing.expect_value(t, report_redact(text, "", context.temp_allocator), text)
}

@(test)
report_journal_tail_keeps_the_failure_and_drops_routine_reads :: proc(t: ^testing.T) {
	_ = os.remove_all(TEST_ROOT)
	defer os.remove_all(TEST_ROOT)
	testing.expect(t, os.make_directory_all(TEST_ROOT) == nil)
	path := "/tmp/hw_odin_diagnostics-test/journal.jsonl"
	journal := strings.concatenate(
		{
			`{"feature":"files","operation":"read_directory","outcome":"started"}`,
			"\n",
			`{"feature":"files","operation":"read_directory","outcome":"succeeded"}`,
			"\n",
			`{"feature":"presentation","operation":"window_host","outcome":"failed","severity":"critical"}`,
			"\n",
			`{"feature":"settings","operation":"save","outcome":"started"}`,
			"\n",
		},
		context.temp_allocator,
	)
	testing.expect(t, os.write_entire_file(path, journal) == nil)

	tail := report_journal_tail(path, context.temp_allocator)
	testing.expect(t, strings.contains(tail, `"operation":"window_host"`))
	testing.expect(t, !strings.contains(tail, "read_directory"))
	testing.expect(t, strings.contains(tail, `"operation":"save"`))
}

@(test)
report_journal_tail_reports_a_missing_journal :: proc(t: ^testing.T) {
	testing.expect_value(t, report_journal_tail("/tmp/hw_odin_diagnostics-test/absent.jsonl", context.temp_allocator), "(no journal)\n")
}

@(test)
app_info_reads_a_bundle_and_filters_by_prefix :: proc(t: ^testing.T) {
	_ = os.remove_all(TEST_ROOT)
	defer os.remove_all(TEST_ROOT)
	contents := "/tmp/hw_odin_diagnostics-test/Fake.app/Contents"
	testing.expect(t, os.make_directory_all(contents) == nil)
	plist := `<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>CFBundleIdentifier</key><string>com.test.fake</string>
	<key>CFBundleName</key><string>FakeApp</string>
	<key>CFBundleDisplayName</key><string>Fake App</string>
	<key>CFBundleShortVersionString</key><string>1.2.3</string>
</dict>
</plist>
`
	testing.expect(t, os.write_entire_file("/tmp/hw_odin_diagnostics-test/Fake.app/Contents/Info.plist", plist) == nil)

	app, ok := app_info("/tmp/hw_odin_diagnostics-test/Fake.app", "com.test.", context.allocator)
	testing.expect(t, ok)
	defer {
		delete(app.name, context.allocator)
		delete(app.display, context.allocator)
		delete(app.bundle_id, context.allocator)
		delete(app.version, context.allocator)
		delete(app.path, context.allocator)
	}
	testing.expect_value(t, app.name, "FakeApp")
	testing.expect_value(t, app.display, "Fake App")
	testing.expect_value(t, app.bundle_id, "com.test.fake")
	testing.expect_value(t, app.version, "1.2.3")

	_, ok = app_info("/tmp/hw_odin_diagnostics-test/Fake.app", "com.other.")
	testing.expect(t, !ok)
}

@(test)
report_default_path_names_the_app :: proc(t: ^testing.T) {
	config := Config{app_name = "hw_fileManager"}
	testing.expect(t, strings.has_suffix(report_default_path(config, context.temp_allocator), "hw_fileManager-diagnostics.txt"))
}
