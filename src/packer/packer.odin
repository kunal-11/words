package packer

import "../assets"
import "base:runtime"
import "core:log"
import "core:mem"
import "core:os"

MAX_ASSETS :: 2048
MAX_GROUPS :: len(assets.Group_Id)

Asset_Type :: enum {
	Bitmap,
	Font,
}

Source :: struct {
	path: string,
	type: Asset_Type,
}

State :: struct {
	groups:      [MAX_GROUPS]assets.Group_Info,
	group_count: u32,

	assets:      [MAX_ASSETS]Source,
	asset_count: u32,
}

begin_group :: proc(state: ^State, id: assets.Group_Id) {
	state.groups[state.group_count] = {
		id          = id,
		begin_asset = state.asset_count,
	}
}

end_group :: proc(state: ^State) {
	state.groups[state.group_count].end_asset = state.asset_count
	state.group_count += 1
}

push_asset :: proc(state: ^State, asset: Source) {
	state.assets[state.asset_count] = asset
	state.asset_count += 1
}

main :: proc() {
	context.logger = log.create_console_logger()
	defer log.destroy_console_logger(context.logger)

	state := new(State, context.temp_allocator)
	{
		begin_group(state, .Font)
		defer end_group(state)
		push_asset(state, {type = .Font, path = ".assets/fonts/jetbrains-mono-regular.ttf"})
	}

	pack_all(state)
}

pack_all :: proc(state: ^State) -> bool {
	runtime.DEFAULT_TEMP_ALLOCATOR_TEMP_GUARD()

	file, file_err := os.open(".assets/pack.pnx", {.Read, .Write, .Create})
	if file_err != nil {
		log.error("pack: error opening pack file for writing")
		return false
	}
	data_offset: u64 = 0

	// leave space for header
	header := assets.Header {
		magic   = assets.MAGIC,
		version = assets.VERSION,
	}
	data_offset += size_of(assets.Header)

	group_bytes := mem.slice_to_bytes(state.groups[0:state.group_count])
	if _, err := os.write_at(file, group_bytes, i64(data_offset)); err != nil {
		log.error("pack: error writing header")
		return false
	}
	header.group_offset = data_offset
	header.group_count = state.group_count
	data_offset += u64(len(group_bytes))

	// leave space for assets info
	header.asset_offset = data_offset
	header.asset_count = state.asset_count
	asset_infos := make([]assets.Asset_Info, state.asset_count, context.temp_allocator)
	data_offset += u64(size_of(assets.Asset_Info)) * u64(state.asset_count)

	for asset, i in state.assets[0:state.asset_count] {
		runtime.DEFAULT_TEMP_ALLOCATOR_TEMP_GUARD()

		switch asset.type {
		case .Font:
			font_file, file_err := os.read_entire_file(
				".assets/fonts/jetbrains-mono-regular.ttf",
				context.temp_allocator,
			)
			if file_err != nil {
				log.error("pack: error loading font file")
				return false
			}

			asset_infos[i] = {
				offset = data_offset,
				info = {font = {size = u32(len(font_file))}},
			}
			if _, err := os.write_at(file, font_file, i64(data_offset)); err != nil {
				log.error("pack: error writing to pack file")
				return false
			}
			data_offset += u64(len(font_file))

		case .Bitmap:
			panic("TODO: support for bitmaps")
		}
	}

	asset_bytes := mem.slice_to_bytes(asset_infos)
	if _, err := os.write_at(file, asset_bytes, i64(header.asset_offset)); err != nil {
		log.error("pack: error writing to pack file")
		return false
	}

	header_bytes := mem.ptr_to_bytes(&header)
	if _, err := os.write_at(file, header_bytes, 0); err != nil {
		log.error("pack: error writing to pack file")
		return false
	}

	return true
}
