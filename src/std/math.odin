package std

is_pow_2 :: proc(val: $T) -> bool {
	return val > 0 && val & (val - 1) == 0
}
