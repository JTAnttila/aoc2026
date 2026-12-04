package day04

import "core:fmt"
import "core:os"
import "core:testing"
import "core:time"

// Shortest instruction list whose repetition matches every known colour of the
// barcode (`?` matches anything). A period p works when all known characters in
// the same residue class (i mod p) agree; p == len always works. Consistency is
// not monotonic in p, so candidates are tried from 1 upwards.
min_instructions :: proc(line: string) -> int {
	n := len(line)
	if n == 0 {
		return 0
	}
	slots: [256]u8 // barcodes longer than 256 would need a heap slot array
	slot_buf: []u8 = slots[:]
	if n > len(slots) {
		slot_buf = make([]u8, n)
	}
	defer if n > len(slots) {delete(slot_buf)}

	#no_bounds_check next_p: for p in 1 ..< n {
		// Cheap necessary condition: known colours exactly p apart must agree.
		// Almost every wrong p fails within a few characters, so the O(n) exact
		// check below only runs for the rare survivors.
		for i in 0 ..< n - p {
			a := line[i]
			b := line[i + p]
			if a != b && a != '?' && b != '?' {
				continue next_p
			}
		}
		for i in 0 ..< p {slot_buf[i] = 0}
		ok := true
		r := 0
		for i in 0 ..< n {
			c := line[i]
			if c != '?' {
				s := slot_buf[r]
				if s == 0 {
					slot_buf[r] = c
				} else if s != c {
					ok = false
					break
				}
			}
			r += 1
			if r == p {r = 0}
		}
		if ok {return p}
	}
	return n
}

solve :: proc(input: string) -> (total: int) {
	start := 0
	n := len(input)
	for i in 0 ..= n {
		if i == n || input[i] == '\n' {
			end := i
			if end > start && input[end - 1] == '\r' {end -= 1}
			if end > start {
				total += min_instructions(input[start:end])
			}
			start = i + 1
		}
	}
	return
}

// Part 2: all lines form one giant barcode (newlines removed).
solve2 :: proc(input: string) -> int {
	buf := make([]u8, len(input))
	defer delete(buf)
	n := 0
	for i in 0 ..< len(input) {
		c := input[i]
		if c != '\n' && c != '\r' {
			buf[n] = c
			n += 1
		}
	}
	return min_instructions(string(buf[:n]))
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
	result1 := solve(string(bytes))
	result2 := solve2(string(bytes))
	elapsed := time.tick_since(start)

	fmt.println("Part 1:", result1)
	fmt.println("Part 2:", result2)
	fmt.printfln("Processing time: %v (%.3f ms)", elapsed, time.duration_milliseconds(elapsed))
}

@(test)
test_single_barcodes :: proc(t: ^testing.T) {
	testing.expect_value(t, min_instructions("rgbrgbrgbr"), 3)
	testing.expect_value(t, min_instructions("?rv"), 2)
	testing.expect_value(t, min_instructions("o??v???y"), 5)
	testing.expect_value(t, min_instructions("??bg?v??"), 4)
	testing.expect_value(t, min_instructions("??b?????"), 1)
	testing.expect_value(t, min_instructions("???"), 1)
	testing.expect_value(t, min_instructions("r"), 1)
}

@(test)
test_example_total :: proc(t: ^testing.T) {
	testing.expect_value(t, solve("rgbrgbrgbr\n?rv\no??v???y\n??bg?v??\n??b?????\n???\n"), 16)
	testing.expect_value(t, solve("rgbrgbrgbr\r\n?rv\r\no??v???y\r\n??bg?v??\r\n??b?????\r\n???"), 16)
}

@(test)
test_long_barcode :: proc(t: ^testing.T) {
	long: [300]u8
	for i in 0 ..< len(long) {long[i] = '?'}
	long[0] = 'r'
	long[299] = 'g'
	testing.expect_value(t, min_instructions(string(long[:])), 2)
}

@(test)
test_part2_example :: proc(t: ^testing.T) {
	doc := "rro??\n?g\n?g???\n??r?????\n??g?\n??\nyy?v?o\n???v\nb?g??\n?y??v?or\n????r?o\n??\n?????\n?r??v?r\n"
	testing.expect_value(t, solve2(doc), 16)
}
