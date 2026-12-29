package words

import "base:runtime"
import "core:log"
import "core:math"

import "../api"
import "../assets"
import "../std"

ROWS :: 15
COLS :: 15

WIDTH  :: 50
HEIGHT :: 50

CELL_SIZE         :: Vec2{60, 60}
CELL_BORDER       :: 1
CELL_BORDER_COLOR :: BLACK

GRID_ORIGN  :: Vec2{100, 100}
GRID_BORDER :: 3

State :: struct {
	is_initialized: bool,

	arena:       std.Arena,
	asset_store: ^assets.Store,
}

init_state :: proc(bytes: []u8, ops: ^api.Ops) -> ^State {
	state := cast(^State)raw_data(bytes)
	if !state.is_initialized {
		state.arena = {
			memory = bytes,
			used   = size_of(State),
		}
		state.asset_store = assets.init(&state.arena, ops)
		state.is_initialized = true
	}
	return state
}

@(export)
update_and_render :: proc "c" (frame: ^api.Frame, memory: ^api.Memory, ops: ^api.Ops) {
	context = runtime.default_context()

	state := init_state(memory.transient_mem, ops)
	assets.process_events(state.asset_store, frame)

	font_id := assets.group_first(state.asset_store, .Font)
	font := assets.get_font(state.asset_store, font_id)
	if font != nil {

		// font is loaded
	} else {
		log.info("")
		assets.load_font(state.asset_store, font_id)
	}

	push_quad(
		frame,
		GRID_ORIGN - GRID_BORDER,
		CELL_SIZE * Vec2{ROWS, COLS} + 2 * GRID_BORDER,
		WHITE,
		GRID_BORDER,
		BLACK,
	)

	p := GRID_ORIGN
	for i in 0 ..< ROWS {
		for j in 0 ..< COLS {
			push_quad(frame, p, CELL_SIZE, WHITE, CELL_BORDER, CELL_BORDER_COLOR)
			p[0] += CELL_SIZE[0]
		}
		p[0] = GRID_ORIGN[0]
		p[1] += CELL_SIZE[1]
	}
}

push_quad :: proc(
	frame: ^api.Frame,
	p: Vec2,
	dims: Vec2,
	tint: Color,
	border: f32,
	border_color: Color,
) {
	half_dims := dims * 0.5
	frame.instance_buf[frame.instance_count] = {
		p            = p + half_dims,
		dims         = half_dims,
		tint         = pack_color_u8(srgb_to_linear_color(tint)),
		radius       = {},
		border_width = border,
		border_color = pack_color_u8(srgb_to_linear_color(border_color)),
	}
	frame.instance_count += 1
}


@(private)
_: api.Update_And_Render = update_and_render

Vec2  :: [2]f32
Color :: [4]f32

WHITE :: Color{1, 1, 1, 1}
BLACK :: Color{0, 0, 0, 1}

pack_color_u8 :: proc(color: Color) -> [4]u8 {
	return {
		u8(math.round(math.clamp(color[0], 0, 1) * 255)),
		u8(math.round(math.clamp(color[1], 0, 1) * 255)),
		u8(math.round(math.clamp(color[2], 0, 1) * 255)),
		u8(math.round(math.clamp(color[3], 0, 1) * 255)),
	}
}

srgb_to_linear_color :: proc(c: Color) -> Color {
	return {srgb_to_linear_dim(c[0]), srgb_to_linear_dim(c[1]), srgb_to_linear_dim(c[2]), c[3]}
}

srgb_to_linear_dim :: proc(v: f32) -> f32 {
	return v <= 0.04045 ? v * 0.0773993808 : math.pow(v * 0.9478672986 + 0.0521327014, 2.4)
}
