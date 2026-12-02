package day02

import "core:fmt"
import "core:os"
import "core:testing"
import "core:time"

COLORS :: "roygbv"

color_index :: proc(c: u8) -> int {
	switch c {
	case 'r': return 0
	case 'o': return 1
	case 'y': return 2
	case 'g': return 3
	case 'b': return 4
	case 'v': return 5
	}
	return -1
}

// Distance from the waypoint at index `from` to the next waypoint of color `to`.
// Staying on the same color means a full lap of 6.
distance :: proc(from, to: int) -> int {
	d := (to - from + len(COLORS)) % len(COLORS)
	return d == 0 ? len(COLORS) : d
}

// Part 1: total distance travelled, starting on a red waypoint (index 0).
part1 :: proc(program: string) -> int {
	pos, total := 0, 0
	for i in 0 ..< len(program) {
		target := color_index(program[i])
		if target < 0 {continue} // skip newlines / whitespace
		total += distance(pos, target)
		pos = target
	}
	return total
}

// Part 2: the instructions may be rearranged. Greedily, at every step pick the
// remaining color that gives the longest move. Each color gives a different
// distance (1..6) from any position, so there are never ties.
part2 :: proc(program: string) -> int {
	remaining: [6]int
	for i in 0 ..< len(program) {
		if c := color_index(program[i]); c >= 0 {remaining[c] += 1}
	}

	pos, total := 0, 0
	for {
		best, best_d := -1, 0
		for c in 0 ..< len(COLORS) {
			if remaining[c] == 0 {continue}
			if d := distance(pos, c); d > best_d {
				best, best_d = c, d
			}
		}
		if best < 0 {break}
		remaining[best] -= 1
		total += best_d
		pos = best
	}
	return total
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

	result1 := part1(string(bytes))
	result2 := part2(string(bytes))

	elapsed := time.tick_since(start)

	fmt.println("Part 1:", result1)
	fmt.println("Part 2:", result2)
	fmt.printfln("Processing time: %v (%.3f ms)", elapsed, time.duration_milliseconds(elapsed))
}

@(test)
test_examples :: proc(t: ^testing.T) {
	testing.expect_value(t, part1("obbvb"), 16)
	testing.expect_value(t, part1("roygbv"), 11)
	testing.expect_value(t, part1("vbgyor"), 30)
	testing.expect_value(t, part1("vvvvvv"), 35)
}

@(test)
test_examples_part2 :: proc(t: ^testing.T) {
	testing.expect_value(t, part2("rybryb"), 32)
	testing.expect_value(t, part2("vrvbvg"), 33)
	testing.expect_value(t, part2("groovyyoyo"), 55)
	testing.expect_value(t, part2("roygbvroygbvroygbv"), 103)
}
