package assets

import ttf "vendor:stb/truetype"

Font :: struct {
	bytes: []u8,
	info:  ttf.fontinfo,
}

parse_font :: proc(font: ^Font) {
	if !ttf.InitFont(&font.info, raw_data(font.bytes), 0) {
		panic("ttf: loading font failed")
	}
}
