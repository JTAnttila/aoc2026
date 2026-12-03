package day03

import "core:fmt"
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
	for i in 0 ..< len(input) {
		switch input[i] {
		case '#':
			append(&trees, Tree{x, y})
			x += 1
		case '.':
			x += 1
		case '\n':
			if x > 0 {
				w = max(w, x)
				y += 1
				x = 0
			}
		}
	}
	if x > 0 { // no trailing newline
		w = max(w, x)
		y += 1
	}
	return trees, w, y
}

// Counts both parts in a single pass.
//
// A square is fixed by a corner `p` and the edge vector v = (dx, dy) leading from
// it to the next corner (counter-clockwise); the other two corners are
// a = p + rot(v) and b = p + v + rot(v) with rot(dx, dy) = (-dy, dx). Of a
// square's four edge vectors exactly one has dx > 0 and dy >= 0, so requiring
// that counts each square exactly once (part 2). The square is grid-aligned
// exactly when dy == 0, which gives part 1 for free.
//
// The map is sparse, so rather than trying every vector we take every tree `q`
// that can be the end of the edge (p + v) and do two O(1) lookups for a and b.
// For a fixed row offset dy the candidates q lie in one row, in an x-range in
// which a and b are guaranteed to be inside the grid; a prefix-count table gives
// that range of the (row-major sorted) tree list without searching.
solve :: proc(trees: []Tree, w, h: i32) -> (part1, part2: int) {
	W, H := int(w), int(h)
	grid := make([]bool, W * H)
	defer delete(grid)
	for t in trees {grid[int(t.y) * W + int(t.x)] = true}

	// prefix[y*W + x] = number of trees in row y with column <= x
	// row_start[y]    = index in `trees` of the first tree of row y
	prefix := make([]u16, W * H)
	defer delete(prefix)
	row_start := make([]int, H + 1)
	defer delete(row_start)
	total := 0
	for y in 0 ..< H {
		row_start[y] = total
		n := u16(0)
		for x in 0 ..< W {
			if grid[y * W + x] {n += 1}
			prefix[y * W + x] = n
		}
		total += int(n)
	}
	row_start[H] = total

	for p in trees {
		px, py := int(p.x), int(p.y)
		// a = (px - dy, py + dx), b = (qx - dy, py + dy + dx): need dy <= px,
		// py + dy + dx <= H - 1 with dx >= 1.
		for dy := 0; dy <= px && py + dy + 1 < H; dy += 1 {
			row := py + dy
			xmax := min(W - 1, px + H - 1 - row)
			if xmax <= px {break}
			lo := row_start[row] + int(prefix[row * W + px])
			hi := row_start[row] + int(prefix[row * W + xmax])
			for q in trees[lo:hi] {
				dx := int(q.x) - px
				if grid[(py + dx) * W + px - dy] && grid[(row + dx) * W + int(q.x) - dy] {
					part2 += 1
					if dy == 0 {part1 += 1}
				}
			}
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
