package words

import "base:runtime"

Memory :: struct {
	permanent_mem: []u8,
	transient_mem: []u8,
}

Frame :: struct {
	screen_dims:    [2]u32,
	instance_buf:   []Instance_2D,
	instance_count: u32,
}

Instance_2D :: struct {
	p:    [2]f32,
	dims: [2]f32,
	tint: [4]u8,
}

update_and_render :: proc "c" (frame: ^Frame, memory: ^Memory) {
	context = runtime.default_context()

	frame.instance_buf[0] = {
		p    = {0, 0},
		dims = {100, 100},
		tint = {255, 255, 255, 255},
	}
	frame.instance_count += 1
}
