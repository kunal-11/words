package platform_linux

import "base:runtime"
import "core:dynlib"
import "core:log"
import "core:mem"
import "core:os"
import "core:sys/linux"
import "core:sys/linux/uring"
import "core:time"
import "xcb"

import api "../api"
import std "../std"
import renderer "../vulkan"

TITLE  :: "Words"
HEIGHT :: 720
WIDTH  :: 1280

LIB_PATH   :: "out/words.so"
ASSET_PATH :: ".assets/pack.pnx"

PERMANENT_MEM_SIZE :: 64 * std.MB
TRANSIENT_MEM_SIZE :: 256 * std.MB

State :: struct {
	conn:   ^xcb.Connection,
	window: xcb.Window,

	wm_protocols:     xcb.Atom,
	wm_delete_window: xcb.Atom,

	render_state: renderer.State,
	height:       u16,
	width:        u16,
	resized:      bool,

	running: bool,

	lib:               dynlib.Library,
	update_and_render: api.Update_And_Render,
	last_load_time:    time.Time,

	ring: uring.Ring,
}

load_lib :: proc(state: ^State) -> bool {
	mtime, err := os.modification_time_by_path(LIB_PATH)
	if err != nil {
		log.error("x11: error reading game lib time")
		return false
	}

	if state.last_load_time._nsec >= mtime._nsec {
		return true
	}


	if state.lib != nil {
		dynlib.unload_library(state.lib)
	}

	lib, ok_lib := dynlib.load_library(LIB_PATH)
	if !ok_lib {
		log.error("x11: error reading game lib")
		return false
	}
	state.lib = lib

	symbol, ok_sym := dynlib.symbol_address(lib, "update_and_render")
	if !ok_sym {
		log.error("x11: lib update_and_render symbol not found")
		return false
	}

	state.update_and_render = cast(api.Update_And_Render)symbol
	state.last_load_time = mtime
	log.info("x11: game reloaded")
	return true
}

init_window :: proc(state: ^State) -> bool {
	screen_index: i32

	state.conn = xcb.connect(nil, &screen_index)
	if xcb.connection_has_error(state.conn) != 0 {
		log.error("x11: could not connect to the X server")
		return false
	}

	screen := xcb.screen_of(state.conn, screen_index)
	state.window = xcb.Window(xcb.generate_id(state.conn))


	state.width = WIDTH
	state.height = HEIGHT
	state.resized = true

	value_mask: u32 = xcb.CW_BACK_PIXMAP | xcb.CW_EVENT_MASK
	EVENT_MASK ::
		xcb.EVENT_MASK_KEY_PRESS |
		xcb.EVENT_MASK_KEY_RELEASE |
		xcb.EVENT_MASK_BUTTON_PRESS |
		xcb.EVENT_MASK_BUTTON_RELEASE |
		xcb.EVENT_MASK_POINTER_MOTION |
		xcb.EVENT_MASK_EXPOSURE |
		xcb.EVENT_MASK_STRUCTURE_NOTIFY |
		xcb.EVENT_MASK_FOCUS_CHANGE
	values := [?]u32{xcb.NONE, EVENT_MASK}
	xcb.create_window(
		state.conn,
		xcb.COPY_FROM_PARENT,
		state.window,
		screen.root,
		0,
		0,
		state.width,
		state.height,
		0,
		xcb.WINDOW_CLASS_INPUT_OUTPUT,
		screen.root_visual,
		value_mask,
		&values,
	)

	title := TITLE
	net_wm_name := xcb.intern(state.conn, "_NET_WM_NAME")
	utf8_string := xcb.intern(state.conn, "UTF8_STRING")
	xcb.change_property(
		state.conn,
		xcb.PROP_MODE_REPLACE,
		state.window,
		net_wm_name,
		utf8_string,
		8,
		u32(len(title)),
		raw_data(title),
	)

	// Close button. Without this, clicking X makes the window manager kill the
	// connection. With it, we get a ClientMessage and can shut down cleanly.
	state.wm_protocols = xcb.intern(state.conn, "WM_PROTOCOLS")
	state.wm_delete_window = xcb.intern(state.conn, "WM_DELETE_WINDOW")
	xcb.change_property(
		state.conn,
		xcb.PROP_MODE_REPLACE,
		state.window,
		state.wm_protocols,
		xcb.ATOM_ATOM,
		32,
		1,
		&state.wm_delete_window,
	)

	xcb.map_window(state.conn, state.window)
	xcb.flush(state.conn)

	return true
}

deinit_window :: proc(state: ^State) {
	xcb.destroy_window(state.conn, state.window)
	xcb.flush(state.conn)
	xcb.disconnect(state.conn)
}

poll_events :: proc(state: ^State) {
	if xcb.connection_has_error(state.conn) != 0 {
		log.error("x11: connection broken")
		state.running = false
		return
	}

	for ev := xcb.poll_for_event(state.conn); ev != nil; ev = xcb.poll_for_event(state.conn) {
		defer xcb.release(ev)

		switch xcb.event_type(ev) {
		case xcb.ERROR_RESPONSE:
			err := (^xcb.Generic_Error)(ev)
			log.infof(
				"X error %d (request %d.%d)",
				err.error_code,
				err.major_code,
				err.minor_code,
			)

		case xcb.KEY_PRESS:
			key := (^xcb.Key_Press_Event)(ev)
			log.infof("key down: keycode %d", key.detail)

		case xcb.KEY_RELEASE:
			key := (^xcb.Key_Release_Event)(ev)
			log.infof("key up:   keycode %d", key.detail)

		case xcb.BUTTON_PRESS:
			btn := (^xcb.Button_Press_Event)(ev)
			log.infof("mouse button %d at (%d, %d)", btn.detail, btn.event_x, btn.event_y)

		case xcb.MOTION_NOTIFY:
		// Very frequent; uncomment to see it.
		// m := (^xcb.Motion_Notify_Event)(ev)
		// fmt.printfln("mouse at (%d, %d)", m.event_x, m.event_y)

		case xcb.EXPOSE:
			expose := (^xcb.Expose_Event)(ev)
			if expose.count == 0 { 	// only redraw after the last Expose in a batch
				log.info("expose: window needs redrawing")
			}

		case xcb.CONFIGURE_NOTIFY:
			// Sent on move and resize. Only resizes matter for rendering.
			cfg := (^xcb.Configure_Notify_Event)(ev)
			if cfg.width != state.width || cfg.height != state.height {
				state.width, state.height = cfg.width, cfg.height
				state.resized = true
			}

		case xcb.FOCUS_IN:
			log.info("focus gained")
		case xcb.FOCUS_OUT:
			log.info("focus lost")

		case xcb.CLIENT_MESSAGE:
			msg := (^xcb.Client_Message_Event)(ev)
			if msg.type == state.wm_protocols &&
			   xcb.Atom(msg.data.data32[0]) == state.wm_delete_window {
				log.info("close button clicked")
				state.running = false
			}
		}
	}
}


App :: struct {
	frame:  api.Frame,
	memory: api.Memory,
	ops:    api.Ops,
}

state := State{}

File :: struct {
	fd: linux.Fd,
}

push_task :: proc "c" (req: api.Task_Request) {
	context = runtime.default_context()

	switch req.type {
	case .Read_File:
		file := cast(^File)req.data.read_file.handle
		buf := req.data.read_file.dest[:req.data.read_file.size]
		_, ok := uring.read(&state.ring, u64(req.id), file.fd, buf, req.data.read_file.offset)
		assert(ok, "uring: submit queue full")

		// submit once per frame or take a list of reqs ?
		_, submit_err := uring.submit(&state.ring)
		assert(submit_err == .NONE, "uring: submit failed")
	}
}

poll_task :: proc "c" (res: ^api.Task_Result) -> bool {
	context = runtime.default_context()

	cques: [1]linux.IO_Uring_CQE
	n := uring.copy_cqes_ready(&state.ring, cques[:])
	if n > 0 {
		log.info("uring: task completed")
		res^ = {
			id   = api.Task_Id(cques[0].user_data),
			data = i64(cques[0].res),
		}
		return true
	}
	return false
}

main :: proc() {
	context.logger = log.create_console_logger()
	defer log.destroy_console_logger(context.logger)

	old_allocator := context.allocator
	context.allocator = mem.panic_allocator()
	defer context.allocator = old_allocator

	// setup io uring
	params := uring.DEFAULT_PARAMS
	if uring.init(&state.ring, &params) != .NONE {
		log.error("uring: init failed")
		return
	}
	defer uring.destroy(&state.ring)

	// setup x11 window
	if !init_window(&state) {
		return
	}
	defer deinit_window(&state)

	render_window := renderer.Window {
		connection = auto_cast state.conn,
		window     = auto_cast state.window,
	}
	if !renderer.init(&state.render_state, render_window) {
		return
	}
	defer renderer.deinit(&state.render_state)

	app_state := App{}

	// ops
	asset_fd, file_err := linux.open(ASSET_PATH, {})
	if file_err != nil {
		log.error("linux: asset file open failed")
		return
	}
	defer linux.close(asset_fd)

	asset_file := File {
		fd = asset_fd,
	}
	app_state.ops = {
		asset_file = api.File_Handle(&asset_file),
		push_task  = push_task,
		poll_task  = poll_task,
	}

	// memory
	permanent_ptr, pmem_err := linux.mmap(
		0,
		PERMANENT_MEM_SIZE,
		{.READ, .WRITE},
		{.PRIVATE, .ANONYMOUS},
	)
	if pmem_err != .NONE {
		log.error("linux: perm mmap failed")
		return
	}
	defer linux.munmap(permanent_ptr, PERMANENT_MEM_SIZE)

	transient_ptr, tmem_err := linux.mmap(
		0,
		TRANSIENT_MEM_SIZE,
		{.READ, .WRITE},
		{.PRIVATE, .ANONYMOUS},
	)
	if tmem_err != .NONE {
		log.error("linux: transient mmap failed")
		return
	}
	defer linux.munmap(transient_ptr, TRANSIENT_MEM_SIZE)

	app_state.memory = {
		permanent_mem = (cast([^]u8)permanent_ptr)[:PERMANENT_MEM_SIZE],
		transient_mem = (cast([^]u8)transient_ptr)[:TRANSIENT_MEM_SIZE],
	}


	// setup app
	TARGET_FPS :: 60
	FRAME_TIME :: time.Second / TARGET_FPS

	FRAME_EPSILON :: 1 * time.Millisecond
	last_frame_time := time.tick_now()

	state.running = true
	for state.running {
		if !renderer.begin_frame(&state.render_state, &app_state.frame) {
			return
		}

		if !load_lib(&state) {
			return
		}

		poll_events(&state)
		if state.resized {
			extent, ok := renderer.resize(
				&state.render_state,
				{width = u32(state.width), height = u32(state.height)},
			)
			if !ok {
				return
			}
			state.width = u16(extent.width)
			state.height = u16(extent.height)
			state.resized = false

			app_state.frame.screen_dims = {extent.width, extent.height}
		}

		state.update_and_render(&app_state.frame, &app_state.memory, &app_state.ops)

		switch renderer.end_frame(&state.render_state, &app_state.frame) {
		case .Success:
		case .Resize_Required:
			state.resized = true
		case .Error:
			return
		}

		sleep_ns := FRAME_TIME - FRAME_EPSILON - time.tick_since(last_frame_time)
		if sleep_ns > 0 do time.sleep(sleep_ns)
		last_frame_time = time.tick_now()
	}
}
