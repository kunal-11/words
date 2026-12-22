// Minimal hand-written bindings for libxcb: just enough to open a window,
// handle input, and receive the close-button message.
//
// Layouts mirror <xcb/xcb.h> and <xcb/xproto.h> (libxcb 1.15).
// Events and replies returned by libxcb are malloc'd: release them with release().
package xcb

import "core:c"
import "core:c/libc"

foreign import lib "system:xcb"

// ---------------------------------------------------------------------------
// Basic IDs. Every X resource is just a 32-bit number.
// ---------------------------------------------------------------------------

Window    :: distinct u32
Atom      :: distinct u32
Colormap  :: distinct u32
Visualid  :: distinct u32
Keycode   :: u8
Button    :: u8
Timestamp :: u32

NONE             :: 0
COPY_FROM_PARENT :: 0

// Opaque handles: only libxcb knows what's inside.
Connection :: struct {}
Setup      :: struct {}

// ---------------------------------------------------------------------------
// Screens
// ---------------------------------------------------------------------------

Screen :: struct {
	root:                  Window,
	default_colormap:      Colormap,
	white_pixel:           u32,
	black_pixel:           u32,
	current_input_masks:   u32,
	width_in_pixels:       u16,
	height_in_pixels:      u16,
	width_in_millimeters:  u16,
	height_in_millimeters: u16,
	min_installed_maps:    u16,
	max_installed_maps:    u16,
	root_visual:           Visualid,
	backing_stores:        u8,
	save_unders:           u8,
	root_depth:            u8,
	allowed_depths_len:    u8,
}

Screen_Iterator :: struct {
	data:  ^Screen,
	rem:   c.int,
	index: c.int,
}

// ---------------------------------------------------------------------------
// Cookies: a request's sequence number, used to fetch its reply later.
// ---------------------------------------------------------------------------

Void_Cookie        :: struct {
	sequence: c.uint,
}
Intern_Atom_Cookie :: struct {
	sequence: c.uint,
}

Intern_Atom_Reply :: struct {
	response_type: u8,
	pad0:          u8,
	sequence:      u16,
	length:        u32,
	atom:          Atom,
}

// ---------------------------------------------------------------------------
// Events. Every event is 32 bytes on the wire (+4 for full_sequence).
// Read response_type from Generic_Event, then cast to the specific struct.
// ---------------------------------------------------------------------------

Generic_Event :: struct {
	response_type: u8,
	pad0:          u8,
	sequence:      u16,
	pad1:          [7]u32,
	full_sequence: u32,
}

Generic_Error :: struct {
	response_type: u8,
	error_code:    u8,
	sequence:      u16,
	resource_id:   u32,
	minor_code:    u16,
	major_code:    u8,
	pad0:          u8,
	pad1:          [5]u32,
	full_sequence: u32,
}

// Shared layout for key press/release, button press/release and motion.
Input_Event :: struct {
	response_type: u8,
	detail:        u8, // keycode, button number, or motion hint
	sequence:      u16,
	time:          Timestamp,
	root:          Window,
	event:         Window,
	child:         Window,
	root_x:        i16,
	root_y:        i16,
	event_x:       i16,
	event_y:       i16,
	state:         u16, // modifier / button mask
	same_screen:   u8,
	pad0:          u8,
}

Key_Press_Event      :: Input_Event
Key_Release_Event    :: Input_Event
Button_Press_Event   :: Input_Event
Button_Release_Event :: Input_Event
Motion_Notify_Event  :: Input_Event

Expose_Event :: struct {
	response_type: u8,
	pad0:          u8,
	sequence:      u16,
	window:        Window,
	x:             u16,
	y:             u16,
	width:         u16,
	height:        u16,
	count:         u16, // how many more Expose events follow
	pad1:          [2]u8,
}

Configure_Notify_Event :: struct {
	response_type:     u8,
	pad0:              u8,
	sequence:          u16,
	event:             Window,
	window:            Window,
	above_sibling:     Window,
	x:                 i16,
	y:                 i16,
	width:             u16,
	height:            u16,
	border_width:      u16,
	override_redirect: u8,
	pad1:              u8,
}

Client_Message_Data :: struct #raw_union {
	data8:  [20]u8,
	data16: [10]u16,
	data32: [5]u32,
}

Client_Message_Event :: struct {
	response_type: u8,
	format:        u8,
	sequence:      u16,
	window:        Window,
	type:          Atom,
	data:          Client_Message_Data,
}

// Event codes (response_type with the "sent by another client" bit masked off).
KEY_PRESS        :: 2
KEY_RELEASE      :: 3
BUTTON_PRESS     :: 4
BUTTON_RELEASE   :: 5
MOTION_NOTIFY    :: 6
FOCUS_IN         :: 9
FOCUS_OUT        :: 10
EXPOSE           :: 12
DESTROY_NOTIFY   :: 17
UNMAP_NOTIFY     :: 18
MAP_NOTIFY       :: 19
CONFIGURE_NOTIFY :: 22
CLIENT_MESSAGE   :: 33

// response_type == 0 means the "event" is actually an error.
ERROR_RESPONSE :: 0

// Strips the high bit set on events sent via SendEvent.
event_type :: #force_inline proc "contextless" (ev: ^Generic_Event) -> u8 {
	return ev.response_type & 0x7f
}

// ---------------------------------------------------------------------------
// Event masks: which events the window wants to receive.
// ---------------------------------------------------------------------------

EVENT_MASK_NO_EVENT         :: 0
EVENT_MASK_KEY_PRESS        :: 1 << 0
EVENT_MASK_KEY_RELEASE      :: 1 << 1
EVENT_MASK_BUTTON_PRESS     :: 1 << 2
EVENT_MASK_BUTTON_RELEASE   :: 1 << 3
EVENT_MASK_ENTER_WINDOW     :: 1 << 4
EVENT_MASK_LEAVE_WINDOW     :: 1 << 5
EVENT_MASK_POINTER_MOTION   :: 1 << 6
EVENT_MASK_EXPOSURE         :: 1 << 15
EVENT_MASK_STRUCTURE_NOTIFY :: 1 << 17
EVENT_MASK_FOCUS_CHANGE     :: 1 << 21

// ---------------------------------------------------------------------------
// Window attributes for create_window's value_mask.
// The value_list must hold values in increasing bit order of these flags.
// ---------------------------------------------------------------------------

CW_BACK_PIXMAP       :: 1 << 0
CW_BACK_PIXEL        :: 1 << 1
CW_BORDER_PIXMAP     :: 1 << 2
CW_BORDER_PIXEL      :: 1 << 3
CW_BIT_GRAVITY       :: 1 << 4
CW_WIN_GRAVITY       :: 1 << 5
CW_BACKING_STORE     :: 1 << 6
CW_BACKING_PLANES    :: 1 << 7
CW_BACKING_PIXEL     :: 1 << 8
CW_OVERRIDE_REDIRECT :: 1 << 9
CW_SAVE_UNDER        :: 1 << 10
CW_EVENT_MASK        :: 1 << 11
CW_DONT_PROPAGATE    :: 1 << 12
CW_COLORMAP          :: 1 << 13
CW_CURSOR            :: 1 << 14

WINDOW_CLASS_COPY_FROM_PARENT :: 0
WINDOW_CLASS_INPUT_OUTPUT     :: 1
WINDOW_CLASS_INPUT_ONLY       :: 2

PROP_MODE_REPLACE :: 0
PROP_MODE_PREPEND :: 1
PROP_MODE_APPEND  :: 2

// Predefined atoms (fixed numbers in the core protocol).
ATOM_ATOM    :: Atom(4)
ATOM_STRING  :: Atom(31)
ATOM_WM_NAME :: Atom(39)

// ---------------------------------------------------------------------------
// Functions
// ---------------------------------------------------------------------------

@(default_calling_convention = "c", link_prefix = "xcb_")
foreign lib {
	connect              :: proc(displayname: cstring, screenp: ^c.int) -> ^Connection ---
	disconnect           :: proc(conn: ^Connection) ---
	connection_has_error :: proc(conn: ^Connection) -> c.int ---
	get_file_descriptor  :: proc(conn: ^Connection) -> c.int ---
	flush                :: proc(conn: ^Connection) -> c.int ---
	generate_id          :: proc(conn: ^Connection) -> u32 ---

	get_setup            :: proc(conn: ^Connection) -> ^Setup ---
	setup_roots_iterator :: proc(setup: ^Setup) -> Screen_Iterator ---
	screen_next          :: proc(it: ^Screen_Iterator) ---

	create_window  :: proc(conn: ^Connection, depth: u8, wid: Window, parent: Window, x, y: i16, width: u16, height: u16, border_width: u16, class: u16, visual: Visualid, value_mask: u32, value_list: rawptr) -> Void_Cookie ---
	map_window     :: proc(conn: ^Connection, window: Window) -> Void_Cookie ---
	destroy_window :: proc(conn: ^Connection, window: Window) -> Void_Cookie ---

	change_property :: proc(conn: ^Connection,
		mode: u8,
		window: Window,
		property: Atom,
		type: Atom,
		format: u8,    // 8, 16 or 32 bits per element
		data_len: u32, // number of elements, not bytes
		data: rawptr,) -> Void_Cookie ---

	intern_atom       :: proc(conn: ^Connection, only_if_exists: u8, name_len: u16, name: cstring) -> Intern_Atom_Cookie ---
	intern_atom_reply :: proc(conn: ^Connection, cookie: Intern_Atom_Cookie, e: ^^Generic_Error) -> ^Intern_Atom_Reply ---

	// Returns nil when no event is queued. Never blocks.
	poll_for_event :: proc(conn: ^Connection) -> ^Generic_Event ---
	// Blocks until an event arrives. Returns nil only if the connection broke.
	wait_for_event :: proc(conn: ^Connection) -> ^Generic_Event ---
}

// libxcb allocates events and replies with malloc.
release :: proc(ptr: rawptr) {
	libc.free(ptr)
}

// ---------------------------------------------------------------------------
// Small helpers
// ---------------------------------------------------------------------------

// Looks up (or creates) an atom by name. Returns NONE on failure.
// This makes a round trip to the server; batch requests if you need many.
intern :: proc(conn: ^Connection, name: string, only_if_exists := false) -> Atom {
	cookie := intern_atom(conn, u8(only_if_exists), u16(len(name)), cstring(raw_data(name)))
	reply := intern_atom_reply(conn, cookie, nil)
	if reply == nil {
		return NONE
	}
	defer release(reply)
	return reply.atom
}

// Returns the screen with the given index from the setup data.
screen_of :: proc(conn: ^Connection, index: c.int) -> ^Screen {
	it := setup_roots_iterator(get_setup(conn))
	for i: c.int = 0; i < index && it.rem > 0; i += 1 {
		screen_next(&it)
	}
	return it.data
}
// Minimal hand-written bindings for libxcb: just enough to open a window,
// handle input, and receive the close-button message.
//
// Layouts mirror <xcb/xcb.h> and <xcb/xproto.h> (libxcb 1.15).
// Events and replies returned by libxcb are malloc'd: release them with release().
