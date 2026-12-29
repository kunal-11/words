package api

Frame :: struct {
	screen_dims:    [2]u32,
	instance_buf:   []Instance_2D,
	instance_count: u32,
}

Instance_2D :: struct {
	p:      [2]f32,
	dims:   [2]f32,
	tint:   [4]u8,
	radius: [4]f32,

	border_width: f32,
	border_color: [4]u8,
}

Memory :: struct {
	permanent_mem: []u8,
	transient_mem: []u8,
}


File_Handle :: distinct rawptr

Read_File :: struct {
	handle: File_Handle,
	offset: u64,
	size:   uintptr,
	dest:   [^]u8,
}

Task_Id :: distinct u64

Task_Type :: enum {
	Read_File,
}

Task_Request :: struct {
	id:   Task_Id,
	type: Task_Type,
	data: struct #raw_union {
		read_file: Read_File,
	},
}

Task_Result :: struct {
	id:   Task_Id,
	data: i64,
}

Ops :: struct {
	asset_file: File_Handle,

	push_task: proc "c" (req: Task_Request),
	poll_task: proc "c" (res: ^Task_Result) -> bool,
}

Update_And_Render :: #type proc "c" (frame: ^Frame, memory: ^Memory, ops: ^Ops)
