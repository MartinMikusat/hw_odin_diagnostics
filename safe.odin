package diagnostics

import "core:fmt"
import "core:os"
import "core:strconv"
import "core:strings"
import devlog "devlog:."

// An app that sees this many consecutive crashed launches should start in safe
// mode: skip the update check, the custom font and the preview, and show a
// recovery surface with diagnostics and a settings reset.
SAFE_MODE_CRASHES :: 2

safe_state_path :: proc(app_name: string, allocator := context.allocator) -> string {
	return fmt.aprintf("%s/Library/Application Support/%s/crash.count", home_directory(), app_name, allocator = allocator)
}

// safe_update_count increments the consecutive-crash counter when the last run
// crashed, resets it otherwise, and returns the new count. Call it after the
// app's devlog has started, so previous_run_crashed is known.
safe_update_count :: proc(app_name: string) -> int {
	path := safe_state_path(app_name, context.temp_allocator)
	count := 0
	if data, read_error := os.read_entire_file(path, context.temp_allocator); read_error == nil {
		if value, ok := strconv.parse_int(strings.trim_space(string(data))); ok {count = value}
	}
	if devlog.global() != nil && devlog.global().previous_run_crashed {
		count += 1
	} else {
		count = 0
	}
	_ = os.write_entire_file(path, fmt.tprintf("%d", count))
	return count
}

safe_clear :: proc(app_name: string) {
	_ = os.remove(safe_state_path(app_name, context.temp_allocator))
}
