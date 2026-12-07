package diagnostics

import "base:intrinsics"
import "core:fmt"
import "core:mem"
import "core:os"
import "core:slice"
import "core:strings"
import NS "core:sys/darwin/Foundation"

// App_Info is one installed hw application: its bundle metadata and whether it
// has ever written a journal.
App_Info :: struct {
	name:        string,
	display:     string,
	bundle_id:   string,
	version:     string,
	path:        string,
	has_journal: bool,
}

// app_scan lists the apps installed in /Applications and ~/Applications whose
// bundle id starts with prefix, newest metadata read from each Info.plist.
app_scan :: proc(prefix: string, allocator := context.allocator) -> []App_Info {
	scratch := make([dynamic]App_Info, 0, 16, context.temp_allocator)
	directories := [2]string{"/Applications", fmt.tprintf("%s/Applications", home_directory())}
	for directory in directories {
		handle, open_error := os.open(directory)
		if open_error != nil {continue}
		infos, read_error := os.read_dir(handle, -1, context.temp_allocator)
		os.close(handle)
		if read_error != nil {continue}
		for info in infos {
			if !strings.has_suffix(info.name, ".app") {continue}
			if app, ok := app_info(info.fullpath, prefix, context.temp_allocator); ok {append(&scratch, app)}
		}
		os.file_info_slice_delete(infos, context.temp_allocator)
	}
	slice.sort_by(scratch[:], proc(a, b: App_Info) -> bool {return a.display < b.display})

	result := make([]App_Info, len(scratch), allocator)
	for app, index in scratch {result[index] = app_info_clone(app, allocator)}
	return result
}

app_info_destroy :: proc(apps: []App_Info, allocator := context.allocator) {
	for app in apps {
		delete(app.name, allocator)
		delete(app.display, allocator)
		delete(app.bundle_id, allocator)
		delete(app.version, allocator)
		delete(app.path, allocator)
	}
	delete(apps, allocator)
}

app_info_clone :: proc(app: App_Info, allocator: mem.Allocator) -> App_Info {
	return {
		name = strings.clone(app.name, allocator),
		display = strings.clone(app.display, allocator),
		bundle_id = strings.clone(app.bundle_id, allocator),
		version = strings.clone(app.version, allocator),
		path = strings.clone(app.path, allocator),
		has_journal = app.has_journal,
	}
}

// app_info reads one bundle. It returns false for a bundle that is not ours or
// has no identifier.
app_info :: proc(path, prefix: string, allocator := context.allocator) -> (App_Info, bool) {
	NS.scoped_autoreleasepool()
	bundle := NS.Bundle_bundleWithPath(ns_string(path))
	if bundle == nil {return {}, false}
	bundle_id_ns := NS.Bundle_bundleIdentifier(bundle)
	if bundle_id_ns == nil {return {}, false}
	bundle_id := NS.String_odinString(bundle_id_ns)
	if !strings.has_prefix(bundle_id, prefix) {return {}, false}
	name := bundle_string(bundle, "CFBundleName")
	if len(name) == 0 {name = bundle_string(bundle, "CFBundleExecutable")}
	display := bundle_string(bundle, "CFBundleDisplayName")
	if len(display) == 0 {display = name}
	return App_Info{
		name = strings.clone(name, allocator),
		display = strings.clone(display, allocator),
		bundle_id = strings.clone(bundle_id, allocator),
		version = strings.clone(bundle_string(bundle, "CFBundleShortVersionString"), allocator),
		path = strings.clone(path, allocator),
		has_journal = has_journal(name),
	}, true
}

bundle_string :: proc(bundle: ^NS.Bundle, key: string) -> string {
	value := NS.Bundle_objectForInfoDictionaryKey(bundle, ns_string(key))
	if value == nil {return ""}
	if !bool(intrinsics.objc_send(NS.BOOL, cast(^NS.Object)value, "isKindOfClass:", intrinsics.objc_find_class("NSString"))) {
		return ""
	}
	return NS.String_odinString(cast(^NS.String)value)
}
