package day03

import "base:intrinsics"
import "core:fmt"
import "core:mem"
import "core:os"
import "core:testing"
import "core:time"

Tree :: struct {
	x, y: i32,
}

// Reads the map into a list of trees (row-major order) and the grid size.
// Tolerates \r\n, a trailing newline and blank lines.
parse :: proc(input: string) -> (trees: [dynamic]Tree, w, h: i32) {
	reserve(&trees, len(input) / 8 + 16)
	x, y: i32
	n := len(input)
	raw := raw_data(input)
	#no_bounds_check for i in 0 ..< n {
		c := raw[i]
		if c == '.' {
			x += 1
		} else if c == '#' {
			append(&trees, Tree{x, y})
			x += 1
		} else if c == '\n' {
			if x > 0 {
				if x > w {w = x}
				y += 1
				x = 0
			}
		}
	}
	if x > 0 { // no trailing newline
		if x > w {w = x}
		y += 1
	}
	return trees, w, y
}

// Counts both parts in a single pass using bitset intersections.
//
// A square is fixed by a corner p = (px, py) and the edge vector v = (dx, dy)
// leading to the next corner (counter-clockwise); the other corners are:
//   q = (px + dx,      py + dy)
//   a = (px - dy,      py + dx)
//   b = (px - dy + dx, py + dy + dx)
// Requiring dx > 0 and dy >= 0 counts each square once (part 2), and dy == 0
// gives the axis-aligned squares (part 1).
//
// For fixed p and dy, all three remaining corners sweep along lines at the exact
// same offset dx >= 1:
//   - q lies on row  (py + dy)               at bit x = px + dx
//   - a lies on col  (px - dy)               at bit y = py + dx
//   - b lies on diag (px - py - 2*dy + H-1)  at bit y = py + dy + dx
//
// Shifting the three bitsets right by (px + 1), (py + 1), and (py + dy + 1)
// aligns all three on dx - 1, so a bitwise AND + popcount counts every valid
// square for (p, dy) at once with no inner loop over q.
solve :: proc(trees: []Tree, w, h: i32) -> (part1, part2: int) {
	W, H := int(w), int(h)
	if W < 2 || H < 2 {
		return 0, 0
	}
	when ODIN_ENDIAN == .Little {
		if W <= FAST_MAX_DIM && H <= FAST_MAX_DIM {
			return solve_fast(trees, W, H)
		}
	}
	return solve_general(trees, W, H)
}

@(private = "file")
FAST_MAX_DIM :: 192
@(private = "file")
MASK56 :: u64(0x00FF_FFFF_FFFF_FFFF)

@(private = "file")
load_u64 :: #force_inline proc "contextless" (p: [^]u8, off: uint) -> u64 {
	return intrinsics.unaligned_load((^u64)(&p[off]))
}

// Zero-allocation stack fast path for grids up to 192x192 on little-endian CPUs.
// Each bitset occupies 32 bytes (24 data bytes + 8 zero padding bytes), so an
// unaligned 64-bit load at byte (shift >> 3) followed by >> (shift & 7) yields
// 56 valid shifted bits in two instructions without cross-word recombining.
@(private = "file")
solve_fast :: proc(trees: []Tree, W, H: int) -> (part1, part2: int) {
	row_bits: [FAST_MAX_DIM][32]u8 = ---
	col_bits: [FAST_MAX_DIM][32]u8 = ---
	diag_bits: [2 * FAST_MAX_DIM][32]u8 = ---
	mem.zero_slice(row_bits[:H])
	mem.zero_slice(col_bits[:W])
	mem.zero_slice(diag_bits[:W + H - 1])

	h_off := H - 1
	#no_bounds_check for t in trees {
		x := uint(t.x)
		y := uint(t.y)
		d := int(t.x) - int(t.y) + h_off
		row_bits[y][x >> 3] |= u8(1) << (x & 7)
		col_bits[x][y >> 3] |= u8(1) << (y & 7)
		diag_bits[d][y >> 3] |= u8(1) << (y & 7)
	}

	#no_bounds_check for p in trees {
		px, py := int(p.x), int(p.y)
		w_rem := W - 1 - px
		h_rem := H - 1 - py
		if w_rem <= 0 || h_rem <= 0 {continue}

		rs := uint(px + 1)
		r_byte := rs >> 3
		r_bit := rs & 7

		cs := uint(py + 1)
		c_byte := cs >> 3
		c_bit := cs & 7

		d0 := px - py + h_off

		// dy == 0 (axis-aligned squares: contributes to both Part 1 and Part 2)
		{
			rb := &row_bits[py][0]
			cb := &col_bits[px][0]
			db := &diag_bits[d0][0]
			max_dx := min(w_rem, h_rem)
			m0 := (load_u64(rb, r_byte) >> r_bit) & (load_u64(cb, c_byte) >> c_bit) & (load_u64(db, c_byte) >> c_bit) & MASK56
			c := int(intrinsics.count_ones(m0))
			if max_dx > 56 {
				m1 := (load_u64(rb, r_byte + 7) >> r_bit) & (load_u64(cb, c_byte + 7) >> c_bit) & (load_u64(db, c_byte + 7) >> c_bit) & MASK56
				c += int(intrinsics.count_ones(m1))
				if max_dx > 112 {
					m2 := (load_u64(rb, r_byte + 14) >> r_bit) & (load_u64(cb, c_byte + 14) >> c_bit) & (load_u64(db, c_byte + 14) >> c_bit) & MASK56
					c += int(intrinsics.count_ones(m2))
					if max_dx > 168 {
						m3 := (load_u64(rb, r_byte + 21) >> r_bit) & (load_u64(cb, c_byte + 21) >> c_bit) & (load_u64(db, c_byte + 21) >> c_bit) & MASK56
						c += int(intrinsics.count_ones(m3))
					}
				}
			}
			part1 += c
			part2 += c
		}

		max_dy := min(px, h_rem - 1)
		if max_dy < 1 {continue}

		// Split dy into ranges by how many 56-bit chunks max_dx = min(w_rem, h_rem - dy) needs.
		dy := 1
		if w_rem > 168 {
			end4 := min(max_dy, h_rem - 169)
			for ; dy <= end4; dy += 1 {
				rb := &row_bits[py + dy][0]
				cb := &col_bits[px - dy][0]
				db := &diag_bits[d0 - 2 * dy][0]
				ds := uint(py + dy + 1)
				d_byte := ds >> 3
				d_bit := ds & 7
				m0 := (load_u64(rb, r_byte) >> r_bit) & (load_u64(cb, c_byte) >> c_bit) & (load_u64(db, d_byte) >> d_bit) & MASK56
				m1 := (load_u64(rb, r_byte + 7) >> r_bit) & (load_u64(cb, c_byte + 7) >> c_bit) & (load_u64(db, d_byte + 7) >> d_bit) & MASK56
				m2 := (load_u64(rb, r_byte + 14) >> r_bit) & (load_u64(cb, c_byte + 14) >> c_bit) & (load_u64(db, d_byte + 14) >> d_bit) & MASK56
				m3 := (load_u64(rb, r_byte + 21) >> r_bit) & (load_u64(cb, c_byte + 21) >> c_bit) & (load_u64(db, d_byte + 21) >> d_bit) & MASK56
				part2 += int(intrinsics.count_ones(m0) + intrinsics.count_ones(m1) + intrinsics.count_ones(m2) + intrinsics.count_ones(m3))
			}
		}

		if w_rem > 112 {
			end3 := min(max_dy, h_rem - 113)
			for ; dy <= end3; dy += 1 {
				rb := &row_bits[py + dy][0]
				cb := &col_bits[px - dy][0]
				db := &diag_bits[d0 - 2 * dy][0]
				ds := uint(py + dy + 1)
				d_byte := ds >> 3
				d_bit := ds & 7
				m0 := (load_u64(rb, r_byte) >> r_bit) & (load_u64(cb, c_byte) >> c_bit) & (load_u64(db, d_byte) >> d_bit) & MASK56
				m1 := (load_u64(rb, r_byte + 7) >> r_bit) & (load_u64(cb, c_byte + 7) >> c_bit) & (load_u64(db, d_byte + 7) >> d_bit) & MASK56
				m2 := (load_u64(rb, r_byte + 14) >> r_bit) & (load_u64(cb, c_byte + 14) >> c_bit) & (load_u64(db, d_byte + 14) >> d_bit) & MASK56
				part2 += int(intrinsics.count_ones(m0) + intrinsics.count_ones(m1) + intrinsics.count_ones(m2))
			}
		}

		if w_rem > 56 {
			end2 := min(max_dy, h_rem - 57)
			for ; dy <= end2; dy += 1 {
				rb := &row_bits[py + dy][0]
				cb := &col_bits[px - dy][0]
				db := &diag_bits[d0 - 2 * dy][0]
				ds := uint(py + dy + 1)
				d_byte := ds >> 3
				d_bit := ds & 7
				m0 := (load_u64(rb, r_byte) >> r_bit) & (load_u64(cb, c_byte) >> c_bit) & (load_u64(db, d_byte) >> d_bit) & MASK56
				m1 := (load_u64(rb, r_byte + 7) >> r_bit) & (load_u64(cb, c_byte + 7) >> c_bit) & (load_u64(db, d_byte + 7) >> d_bit) & MASK56
				part2 += int(intrinsics.count_ones(m0) + intrinsics.count_ones(m1))
			}
		}

		for ; dy <= max_dy; dy += 1 {
			rb := &row_bits[py + dy][0]
			cb := &col_bits[px - dy][0]
			db := &diag_bits[d0 - 2 * dy][0]
			ds := uint(py + dy + 1)
			d_byte := ds >> 3
			d_bit := ds & 7
			m0 := (load_u64(rb, r_byte) >> r_bit) & (load_u64(cb, c_byte) >> c_bit) & (load_u64(db, d_byte) >> d_bit) & MASK56
			part2 += int(intrinsics.count_ones(m0))
		}
	}
	return
}

// Portable fallback for arbitrary grid dimensions (or big-endian targets).
@(private = "file")
solve_general :: proc(trees: []Tree, W, H: int) -> (part1, part2: int) {
	words := (max(W, H) + 63) / 64 + 1 // +1 trailing zero sentinel word
	row_bits := make([]u64, H * words)
	defer delete(row_bits)
	col_bits := make([]u64, W * words)
	defer delete(col_bits)
	diag_bits := make([]u64, (W + H - 1) * words)
	defer delete(diag_bits)

	h_off := H - 1
	#no_bounds_check for t in trees {
		x := uint(t.x)
		y := uint(t.y)
		d := int(t.x) - int(t.y) + h_off
		row_bits[int(t.y) * words + int(x >> 6)] |= u64(1) << (x & 63)
		col_bits[int(t.x) * words + int(y >> 6)] |= u64(1) << (y & 63)
		diag_bits[d * words + int(y >> 6)] |= u64(1) << (y & 63)
	}

	#no_bounds_check for p in trees {
		px, py := int(p.x), int(p.y)
		w_rem := W - 1 - px
		h_rem := H - 1 - py
		if w_rem <= 0 || h_rem <= 0 {continue}

		rs := uint(px + 1)
		rs_w := int(rs >> 6)
		rs_b := rs & 63
		rs_inv := 63 - rs_b

		cs := uint(py + 1)
		cs_w := int(cs >> 6)
		cs_b := cs & 63
		cs_inv := 63 - cs_b

		d0 := px - py + h_off
		max_dy := min(px, h_rem - 1)

		for dy in 0 ..= max_dy {
			max_dx := min(w_rem, h_rem - dy)
			n_words := (max_dx + 63) >> 6

			rb := row_bits[(py + dy) * words:]
			cb := col_bits[(px - dy) * words:]
			db := diag_bits[(d0 - 2 * dy) * words:]

			ds := uint(py + dy + 1)
			ds_w := int(ds >> 6)
			ds_b := ds & 63
			ds_inv := 63 - ds_b

			c := 0
			for k in 0 ..< n_words {
				rw := (rb[rs_w + k] >> rs_b) | ((rb[rs_w + k + 1] << 1) << rs_inv)
				cw := (cb[cs_w + k] >> cs_b) | ((cb[cs_w + k + 1] << 1) << cs_inv)
				dw := (db[ds_w + k] >> ds_b) | ((db[ds_w + k + 1] << 1) << ds_inv)
				c += int(intrinsics.count_ones(rw & cw & dw))
			}
			part2 += c
			if dy == 0 {part1 += c}
		}
	}
	return
}

main :: proc() {
	path := "input.txt"
	if len(os.args) > 1 {
		path = os.args[1]
	}

	bytes, err := os.read_entire_file(path, context.allocator)
	if err != nil {
		fmt.eprintfln("Could not read %s: %v", path, err)
		os.exit(1)
	}
	defer delete(bytes)

	// Timing starts once the file is in memory and ends when the result is ready.
	start := time.tick_now()

	trees, w, h := parse(string(bytes))
	defer delete(trees)
	result1, result2 := solve(trees[:], w, h)

	elapsed := time.tick_since(start)

	fmt.println("Part 1:", result1)
	fmt.println("Part 2:", result2)
	fmt.printfln("Processing time: %v (%.3f ms)", elapsed, time.duration_milliseconds(elapsed))
}

@(private = "file")
count_both :: proc(input: string) -> (int, int) {
	trees, w, h := parse(input)
	defer delete(trees)
	return solve(trees[:], w, h)
}

@(private = "file")
count_squares :: proc(input: string) -> int {
	p1, _ := count_both(input)
	return p1
}

@(private = "file")
count_all_squares :: proc(input: string) -> int {
	_, p2 := count_both(input)
	return p2
}

@(test)
test_one_square :: proc(t: ^testing.T) {
	testing.expect_value(t, count_squares("#...#\n.....\n.....\n.....\n#...#"), 1)
	testing.expect_value(t, count_squares(".#..#\n.....\n.....\n.#..#\n....."), 1)
	testing.expect_value(t, count_squares(".##..\n.##..\n....."), 1)
	testing.expect_value(t, count_squares("#.###\n.##.#\n##.##\n.#.#.\n.##.#"), 1)
}

@(test)
test_two_squares :: proc(t: ^testing.T) {
	testing.expect_value(t, count_squares("#..#\n.##.\n.##.\n#..#"), 2)
	testing.expect_value(t, count_squares("#...#\n.....\n..#.#\n.....\n#.#.#"), 2)
	testing.expect_value(
		t,
		count_squares("#...#..\n.......\n..#...#\n.......\n#...#..\n.......\n..#...#"),
		2,
	)
	testing.expect_value(t, count_squares(".##..\n.##.#\n.....\n#.##.\n..##."), 2)
}

@(test)
test_five_squares :: proc(t: ^testing.T) {
	testing.expect_value(t, count_squares("#.#.#\n.....\n#.#.#\n.....\n#.#.#"), 5)
}

@(test)
test_thirty_squares :: proc(t: ^testing.T) {
	testing.expect_value(t, count_squares("#####\n#####\n#####\n#####\n#####"), 30)
	testing.expect_value(t, count_squares("#####\r\n#####\r\n#####\r\n#####\r\n#####\r\n"), 30)
}

@(test)
test_rotated_one_square :: proc(t: ^testing.T) {
	testing.expect_value(t, count_all_squares("#...#\n.....\n.....\n.....\n#...#"), 1)
	testing.expect_value(t, count_all_squares(".#...\n....#\n.....\n#....\n...#."), 1)
	testing.expect_value(t, count_all_squares("..#..\n.....\n#...#\n.....\n..#.."), 1)
	testing.expect_value(
		t,
		count_all_squares("....#..\n.......\n#......\n.......\n......#\n.......\n..#...."),
		1,
	)
}

@(test)
test_rotated_six_squares :: proc(t: ^testing.T) {
	testing.expect_value(
		t,
		count_all_squares("#..#..#\n.......\n.......\n#..#..#\n.......\n.......\n#..#..#"),
		6,
	)
	testing.expect_value(
		t,
		count_all_squares("..#....\n....#..\n.#....#\n...#...\n#....#.\n..#....\n....#.."),
		6,
	)
}

@(test)
test_rotated_five_and_196 :: proc(t: ^testing.T) {
	testing.expect_value(t, count_all_squares("#.###\n.##.#\n##.##\n.#.#.\n.##.#"), 5)
	testing.expect_value(
		t,
		count_all_squares("#######\n#######\n#######\n#######\n#######\n#######\n#######"),
		196,
	)
}

@(test)
test_fast_and_general_agree_and_large_grid :: proc(t: ^testing.T) {
	// Cross-check fast path vs general path across chunk boundaries (56, 64, 112, 128, 168, 192).
	trees := [?]Tree{
		// Axis-aligned square of side 170 (spans > 168 boundary)
		{1, 1}, {171, 1}, {1, 171}, {171, 171},
		// Rotated square with dx = 120, dy = 60 (spans > 112 and > 168 boundaries)
		{65, 5}, {185, 65}, {5, 125}, {125, 185},
	}
	p1_fast, p2_fast := solve_fast(trees[:], 192, 192)
	p1_gen, p2_gen := solve_general(trees[:], 192, 192)
	testing.expect_value(t, p1_fast, 1)
	testing.expect_value(t, p2_fast, 2)
	testing.expect_value(t, p1_gen, p1_fast)
	testing.expect_value(t, p2_gen, p2_fast)

	// Grid larger than FAST_MAX_DIM exercises solve_general through solve().
	large_trees := [?]Tree{
		{10, 10}, {210, 10}, {10, 210}, {210, 210}, // axis-aligned 200x200
		{100, 20}, {250, 70}, {50, 170}, {200, 220}, // rotated dx=150, dy=50
	}
	lp1, lp2 := solve(large_trees[:], 260, 260)
	testing.expect_value(t, lp1, 1)
	testing.expect_value(t, lp2, 2)
}
