package assets

MAGIC   :: [4]u8{'P', 'A', 'N', 'X'}
VERSION :: 0

Header :: struct {
	magic:   [4]u8,
	version: u32,

	group_offset: u64,
	group_count:  u32,

	asset_offset: u64,
	asset_count:  u32,
}

Group_Id :: enum {
	Font,
}

Group_Info :: struct {
	id:          Group_Id,
	begin_asset: u32,
	end_asset:   u32,
}

Font_Info :: struct {
	size: u32,
}

Bitmap_Info :: struct {
	height: u16,
	width:  u16,
}

Asset_Info :: struct {
	offset: u64,
	info:   struct #raw_union {
		font:   Font_Info,
		bitmap: Bitmap_Info,
	},
}

// layout
//     Header
//     Group Infos
//     Asset Infos
//     <data>
