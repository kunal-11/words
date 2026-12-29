package std

KB :: 1 << 10
MB :: 1 << 20
GB :: 1 << 30

align_down :: proc(val: $T, align: T) -> T {
	assert(is_pow_2(align))
	return val & ~(align - 1)
}

align_up :: proc(val: $T, align: T) -> T {
	return align_down(val + align - 1, align)
}

Arena :: struct {
	memory: []byte,
	used:   uintptr,
}

sub_arena :: proc(arena: ^Arena, size: uintptr) -> Arena {
	bytes := arena_push_array(arena, byte, size)
	return {memory = bytes}
}

arena_push_bytes :: proc(arena: ^Arena, size, align: uintptr) -> []byte {
	base := uintptr(raw_data(arena.memory))
	capacity := uintptr(len(arena.memory))
	start := align_up(base + arena.used, align) - base

	assert(start <= capacity && size <= capacity - start, "arena: OOM")
	arena.used = start + size
	return arena.memory[start:arena.used]
}

arena_push_struct :: proc(arena: ^Arena, $T: typeid) -> ^T {
	bytes := arena_push_bytes(arena, size_of(T), align_of(T))
	return cast(^T)raw_data(bytes)
}

arena_push_array :: proc(arena: ^Arena, $T: typeid, size: uintptr) -> []T {
	bytes := arena_push_bytes(arena, size_of(T) * size, align_of(T))
	return (cast([^]T)raw_data(bytes))[:size]
}

Flusher :: struct {
	arena: ^Arena,
	mark:  uintptr,
}

flusher_begin :: proc(arena: ^Arena) -> Flusher {
	return {arena = arena, mark = arena.used}
}

flusher_end :: proc(flusher: Flusher) {
	flusher.arena.used = flusher.mark
}
