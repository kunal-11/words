package assets

import "../api"
import "../std"

Metadata_Type :: enum u32 {
	Header,
	Groups,
	Assets,
}

Task_Id :: struct #packed {
	type: Task_Type,
	data: struct #raw_union {
		metadata: Metadata_Type,
		font:     Asset_Id,
	},
}

Init_State :: struct {
	flusher: std.Flusher,

	header: Header,

	groups: []Group_Info,
	assets: []Asset_Info,

	loaded: bit_set[Metadata_Type;u8],
}

init :: proc(arena: ^std.Arena, ops: ^api.Ops) -> ^Store {
	store := std.arena_push_struct(arena, Store)
	store^ = {
		arena = std.sub_arena(arena, STORE_SIZE),
		init  = {},
		ops   = ops,
	}

	task := api.Task_Request {
		id = transmute(api.Task_Id)Task_Id{type = .Metadata, data = {metadata = .Header}},
		type = .Read_File,
		data = {
			read_file = {
				handle = ops.asset_file,
				offset = 0,
				size = size_of(Header),
				dest = cast([^]u8)&store.init.header,
			},
		},
	}
	ops.push_task(task)

	return store
}

handle_metadata_event :: proc(store: ^Store, type: Metadata_Type, data: i64) {
	switch type {
	case .Header:
		assert(data == size_of(Header))
		header := &store.init.header
		assert(header.magic == MAGIC)
		assert(header.version == VERSION)
		store.init.loaded += {.Header}

		store.assets = std.arena_push_array(&store.arena, Asset, uintptr(header.asset_count + 1))
		store.init.flusher = std.flusher_begin(&store.arena)

		store.init.assets = std.arena_push_array(
			&store.arena,
			Asset_Info,
			uintptr(header.asset_count),
		)
		asset_task := api.Task_Request {
			id = transmute(api.Task_Id)Task_Id{type = .Metadata, data = {metadata = .Assets}},
			type = .Read_File,
			data = {
				read_file = {
					handle = store.ops.asset_file,
					offset = header.asset_offset,
					size = uintptr(header.asset_count) * size_of(Asset_Info),
					dest = cast([^]u8)raw_data(store.init.assets),
				},
			},
		}
		store.ops.push_task(asset_task)

		store.init.groups = std.arena_push_array(
			&store.arena,
			Group_Info,
			uintptr(header.group_count),
		)
		group_task := api.Task_Request {
			id = transmute(api.Task_Id)Task_Id{type = .Metadata, data = {metadata = .Groups}},
			type = .Read_File,
			data = {
				read_file = {
					handle = store.ops.asset_file,
					offset = header.group_offset,
					size = uintptr(header.group_count) * size_of(Group_Info),
					dest = cast([^]u8)raw_data(store.init.groups),
				},
			},
		}
		store.ops.push_task(group_task)
	case .Groups:
		assert(data == i64(store.init.header.group_count) * size_of(Group_Info))
		store.init.loaded += {.Groups}
		if store.init.loaded == {.Header, .Groups, .Assets} {
			finish_init(store)
		}
	case .Assets:
		assert(data == i64(store.init.header.asset_count) * size_of(Asset_Info))
		store.init.loaded += {.Assets}
		if store.init.loaded == {.Header, .Groups, .Assets} {
			finish_init(store)
		}
	}
}

finish_init :: proc(store: ^Store) {
	for group in store.init.groups {
		assert(store.groups[group.id].begin_asset == 0)
		assert(store.groups[group.id].end_asset == 0)
		store.groups[group.id] = {
			begin_asset = group.begin_asset + 1,
			end_asset   = group.end_asset + 1,
		}
	}

	for asset, i in store.init.assets {
		store.assets[i + 1] = {
			pack = asset,
		}
	}

	std.flusher_end(store.init.flusher)
	store.init = {}
	store.loaded = true
}
