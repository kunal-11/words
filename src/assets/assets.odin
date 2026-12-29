package assets

import "../api"
import "../std"

Task_Type :: enum u32 {
	Metadata,
	Font,
}

Asset_Id   :: distinct u32
ASSET_NONE :: Asset_Id(0)

Status :: enum {
	Unloaded,
	Loading,
	Loaded,
}

Asset :: struct {
	status:     Status,
	memory:     struct #raw_union {
		font: ^Font,
	},
	using pack: Asset_Info,
}

Group :: struct {
	begin_asset: u32,
	end_asset:   u32,
}

Store :: struct {
	arena: std.Arena,

	init:   Init_State,
	loaded: bool,

	ops:    ^api.Ops,
	groups: [len(Group_Id)]Group,
	assets: []Asset,
}

STORE_SIZE :: 8 * std.MB

process_events :: proc(store: ^Store, frame: ^api.Frame) {
	result: api.Task_Result
	for store.ops.poll_task(&result) {
		task_id := transmute(Task_Id)result.id
		switch (task_id.type) {
		case .Metadata:
			handle_metadata_event(store, task_id.data.metadata, result.data)
		case .Font:
			handle_font_event(store, task_id.data.font, result.data)
		}
	}
}

handle_font_event :: proc(store: ^Store, asset_id: Asset_Id, data: i64) {
	assert(asset_id != ASSET_NONE)
	asset := &store.assets[asset_id]
	assert(asset.status == .Loading)

	parse_font(asset.memory.font)
	asset.status = .Loaded
}

group_first :: proc(store: ^Store, group_id: Group_Id) -> Asset_Id {
	group := &store.groups[group_id]
	assert(group.begin_asset == 0 || group.begin_asset < group.end_asset)
	return Asset_Id(group.begin_asset)
}

load_font :: proc(store: ^Store, id: Asset_Id) {
	if id == ASSET_NONE do return
	asset := &store.assets[id]

	if asset.status == .Unloaded {
		asset.status = .Loading
		font := std.arena_push_struct(&store.arena, Font)
		font^ = {
			bytes = std.arena_push_array(&store.arena, u8, uintptr(asset.info.font.size)),
		}
		asset.memory.font = font
		task := api.Task_Request {
			id = transmute(api.Task_Id)Task_Id{type = .Font, data = {font = id}},
			type = .Read_File,
			data = {
				read_file = {
					handle = store.ops.asset_file,
					offset = asset.offset,
					size = uintptr(asset.info.font.size),
					dest = cast([^]u8)raw_data(font.bytes),
				},
			},
		}
		store.ops.push_task(task)
	}
}

get_font :: proc(store: ^Store, id: Asset_Id) -> ^Font {
	asset := &store.assets[id]
	if asset.status == .Loaded {
		return asset.memory.font
	} else {
		return nil
	}
}
