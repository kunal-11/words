package platform_linux

import "core:log"
import "core:mem"
import "core:time"
import "xcb"

import renderer "../vulkan"
import app "../words"

TITLE  :: "Words"
HEIGHT :: 720
WIDTH  :: 1280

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
}

App :: struct {
	frame:  app.Frame,
	memory: app.Memory,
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


main :: proc() {
	context.logger = log.create_console_logger()
	defer log.destroy_console_logger(context.logger)

	old_allocator := context.allocator
	context.allocator = mem.panic_allocator()
	defer context.allocator = old_allocator

	state := State{}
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

	TARGET_FPS :: 60
	FRAME_TIME :: time.Second / TARGET_FPS

	FRAME_EPSILON :: 1 * time.Millisecond
	last_frame_time := time.tick_now()

	app_state := App {
		frame  = {},
		memory = {},
	}

	state.running = true
	for state.running {
		if !renderer.begin_frame(&state.render_state, &app_state.frame) {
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

		app.update_and_render(&app_state.frame, &app_state.memory)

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
