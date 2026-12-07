// Package diagnostics builds the redacted support report hw applications hand
// to their operator. It reads the app's hw_odin_devlog journal, the macOS crash
// reports and the run marker, and never opens the journal itself, so it also
// works when the app cannot start.
package diagnostics

import "base:intrinsics"
import "core:fmt"
import "core:os"
import "core:strings"
import "core:time"
import NS "core:sys/darwin/Foundation"
import devlog "devlog:."

// Config identifies one application. app_name is the devlog key and the
// Application Support subdirectory the app writes to; it must equal the app's
// CFBundleName.
Config :: struct {
	app_name:     string,
	display_name: string,
	bundle_id:    string,
	version:      string,
}

REPORT_TAIL_LINES :: 80
REPORT_CRASH_CONTEXT :: 30
REPORT_CRASH_LINES :: 80

// ns_string wraps a value as an autoreleased NSString.
ns_string :: proc(value: string) -> ^NS.String {
	cstring := strings.clone_to_cstring(value, context.temp_allocator)
	return intrinsics.objc_send(^NS.String, cast(^NS.Object)intrinsics.objc_find_class("NSString"), "stringWithUTF8String:", cstring)
}

home_directory :: proc() -> string {
	return os.get_env("HOME", context.temp_allocator)
}

// directory_for is the journal directory of an app: the same one the app's own
// devlog writes.
directory_for :: proc(app_name: string, allocator := context.allocator) -> string {
	return devlog.default_directory(app_name, "app", allocator)
}

journal_path :: proc(app_name: string, allocator := context.allocator) -> string {
	return fmt.aprintf("%s/devlog.jsonl", directory_for(app_name, context.temp_allocator), allocator = allocator)
}

marker_path :: proc(app_name: string, allocator := context.allocator) -> string {
	return fmt.aprintf("%s/running.marker", directory_for(app_name, context.temp_allocator), allocator = allocator)
}

has_journal :: proc(app_name: string) -> bool {
	return os.exists(journal_path(app_name, context.temp_allocator))
}

report_default_path :: proc(config: Config, allocator := context.allocator) -> string {
	return fmt.aprintf("%s/Desktop/%s-diagnostics.txt", home_directory(), config.app_name, allocator = allocator)
}

// report_redact keeps the user's home directory out of anything they might send.
// Always returns a newly allocated string in `allocator`.
report_redact :: proc(text, home: string, allocator := context.allocator) -> string {
	if len(home) == 0 {return strings.clone(text, allocator)}
	output, was_alloc := strings.replace_all(text, home, "~", allocator)
	if !was_alloc {return strings.clone(output, allocator)}
	return output
}

// report_build assembles the report: an environment header, the journal around
// the last failure, and the newest matching macOS crash report.
report_build :: proc(config: Config, allocator := context.allocator) -> string {
	NS.scoped_autoreleasepool()
	home := home_directory()
	builder := strings.builder_make(context.temp_allocator)
	defer strings.builder_destroy(&builder)
	process := NS.ProcessInfo_processInfo()
	os_version := process != nil ? NS.String_odinString(NS.ProcessInfo_operatingSystemVersionString(process)) : "unknown"
	crashed := os.exists(marker_path(config.app_name, context.temp_allocator))

	fmt.sbprintf(&builder, "%s diagnostics\n", config.display_name)
	fmt.sbprintf(&builder, "version: %s\n", config.version)
	fmt.sbprintf(&builder, "bundle: %s\n", config.bundle_id)
	fmt.sbprintf(&builder, "macOS: %s\n", os_version)
	fmt.sbprintf(&builder, "arch: %v\n", ODIN_ARCH)
	fmt.sbprintf(&builder, "previous run crashed: %s\n", crashed ? "yes" : "no")
	fmt.sbprintf(&builder, "generated: %v\n", time.now())
	fmt.sbprintf(&builder, "\n--- journal ---\n%s", report_journal_tail(journal_path(config.app_name, context.temp_allocator), context.temp_allocator))
	fmt.sbprintf(&builder, "\n--- crash report ---\n%s", report_crash_report(config, context.temp_allocator))

	return report_redact(strings.to_string(builder), home, allocator)
}

report_failure :: proc(line: string) -> bool {
	return strings.contains(line, `"outcome":"failed"`) || strings.contains(line, `"severity":"error"`) || strings.contains(line, `"severity":"critical"`) || strings.contains(line, `"severity":"warning"`)
}

// report_routine drops the per-directory read records that dominate the journal
// and say nothing about why something went wrong.
report_routine :: proc(line: string) -> bool {
	return strings.contains(line, `"feature":"files"`) && strings.contains(line, `"operation":"read_directory"`)
}

// report_journal_tail keeps the last failure with its surrounding records, or the
// plain tail when nothing failed.
report_journal_tail :: proc(path: string, allocator := context.allocator) -> string {
	data, read_error := os.read_entire_file(path, context.temp_allocator)
	if read_error != nil {return strings.clone("(no journal)\n", allocator)}
	lines := strings.split_lines(string(data), context.temp_allocator)
	if len(lines) == 0 {return strings.clone("(empty journal)\n", allocator)}
	last_failure := -1
	for line, index in lines {
		if report_failure(line) {last_failure = index}
	}
	tail_start := max(len(lines)-REPORT_TAIL_LINES, 0)
	builder := strings.builder_make(allocator)
	if last_failure >= 0 && last_failure+REPORT_CRASH_CONTEXT < tail_start {
		fail_start := max(last_failure-REPORT_CRASH_CONTEXT, 0)
		fail_end := min(last_failure+REPORT_CRASH_CONTEXT, len(lines))
		for index in fail_start ..< fail_end {
			if report_routine(lines[index]) {continue}
			fmt.sbprintf(&builder, "%s\n", lines[index])
		}
		fmt.sbprintf(&builder, "...\n")
		for index in tail_start ..< len(lines) {
			if report_routine(lines[index]) {continue}
			fmt.sbprintf(&builder, "%s\n", lines[index])
		}
	} else {
		start := tail_start
		if last_failure >= 0 {
			start = min(start, max(last_failure-REPORT_CRASH_CONTEXT, 0))
		}
		for index in start ..< len(lines) {
			if report_routine(lines[index]) {continue}
			fmt.sbprintf(&builder, "%s\n", lines[index])
		}
	}
	return strings.to_string(builder)
}

// report_crash_report returns the newest macOS crash report for this app, if any.
report_crash_report :: proc(config: Config, allocator := context.allocator) -> string {
	directory := fmt.tprintf("%s/Library/Logs/DiagnosticReports", home_directory())
	handle, open_error := os.open(directory)
	if open_error != nil {return strings.clone("(no crash reports)\n", allocator)}
	defer os.close(handle)
	infos, read_error := os.read_dir(handle, -1, context.temp_allocator)
	if read_error != nil {return strings.clone("(no crash reports)\n", allocator)}
	defer os.file_info_slice_delete(infos, context.temp_allocator)

	bundle_marker := strings.concatenate({config.display_name, ".app"}, context.temp_allocator)
	best := ""
	best_time: time.Time
	for info in infos {
		if !strings.has_suffix(info.name, ".ips") {continue}
		data, file_error := os.read_entire_file(info.fullpath, context.temp_allocator)
		if file_error != nil {continue}
		text := string(data)
		matched_bundle := len(config.bundle_id) > 0 && strings.contains(text, config.bundle_id)
		matched_display := len(config.display_name) > 0 && strings.contains(text, bundle_marker)
		if !matched_bundle && !matched_display {continue}
		if len(best) == 0 || time.diff(best_time, info.modification_time) > 0 {
			best = strings.clone(info.fullpath, context.temp_allocator)
			best_time = info.modification_time
		}
	}
	if len(best) == 0 {return strings.clone("(no crash reports)\n", allocator)}

	data, _ := os.read_entire_file(best, context.temp_allocator)
	lines := strings.split_lines(string(data), context.temp_allocator)
	builder := strings.builder_make(allocator)
	fmt.sbprintf(&builder, "file: %s\n", best)
	for index in 0 ..< min(len(lines), REPORT_CRASH_LINES) {fmt.sbprintf(&builder, "%s\n", lines[index])}
	return strings.to_string(builder)
}

report_write_file :: proc(config: Config, path: string, allocator := context.allocator) -> bool {
	text := report_build(config, allocator)
	defer delete(text, allocator)
	return os.write_entire_file(path, text) == nil
}

reveal_path :: proc(path: string) {
	_, stdout, stderr, _ := os.process_exec(os.Process_Desc{command = []string{"/usr/bin/open", "-R", path}}, context.allocator)
	delete(stdout)
	delete(stderr)
}

copy_to_clipboard :: proc(text: string) -> bool {
	NS.scoped_autoreleasepool()
	pasteboard := intrinsics.objc_send(^NS.Object, cast(^NS.Object)intrinsics.objc_find_class("NSPasteboard"), "generalPasteboard")
	if pasteboard == nil {return false}
	_ = intrinsics.objc_send(i64, pasteboard, "clearContents")
	return bool(intrinsics.objc_send(NS.BOOL, pasteboard, "setString:forType:", ns_string(text), ns_string("public.utf8-plain-text")))
}

// run_diagnostics is the headless path an app's `--diagnostics` flag uses. It
// writes a file by default; --stdout prints, --out=PATH overrides, --reveal
// shows the file in Finder.
run_diagnostics :: proc(config: Config, arguments: []string, allocator := context.allocator) -> bool {
	out := ""
	to_stdout := false
	reveal := false
	for argument in arguments {
		switch {
		case strings.has_prefix(argument, "--out="): out = strings.trim_prefix(argument, "--out=")
		case argument == "--stdout": to_stdout = true
		case argument == "--reveal": reveal = true
		}
	}
	text := report_build(config, allocator)
	defer delete(text, allocator)
	if to_stdout {
		fmt.print(text)
		return true
	}
	if len(out) == 0 {out = report_default_path(config, context.temp_allocator)}
	if os.write_entire_file(out, text) != nil {
		fmt.eprintln("diagnostics: could not write the report")
		return false
	}
	if reveal {reveal_path(out)}
	fmt.printf("wrote %s\n", out)
	return true
}
