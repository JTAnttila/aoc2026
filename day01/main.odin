package day01

import "core:fmt"
import "core:os"
import "core:slice"
import "core:strconv"
import "core:strings"
import "core:time"

Count :: struct {
	id:    int,
	count: int,
}

count_ids :: proc(ids: []int, descending: bool) -> [dynamic]Count {
	counts := make(map[int]int)
	defer delete(counts)
	for id in ids {
		counts[id] += 1
	}

	entries := make([dynamic]Count, 0, len(counts))
	for id, count in counts {
		append(&entries, Count{id, count})
	}
	if descending {
		slice.sort_by(entries[:], proc(a, b: Count) -> bool {
			return a.count != b.count ? a.count > b.count : a.id < b.id
		})
	} else {
		slice.sort_by(entries[:], proc(a, b: Count) -> bool {
			return a.count != b.count ? a.count < b.count : a.id < b.id
		})
	}
	return entries
}

product_of_first_three :: proc(entries: []Count) -> int {
	result := 1
	for i in 0 ..< min(3, len(entries)) {
		result *= entries[i].id
	}
	return result
}

// Part 1: multiply together the three IDs that appear most often.
part1 :: proc(ids: []int) -> int {
	entries := count_ids(ids, true)
	defer delete(entries)
	return product_of_first_three(entries[:])
}

// Part 2: multiply together the three IDs that appear least often.
part2 :: proc(ids: []int) -> int {
	entries := count_ids(ids, false)
	defer delete(entries)
	return product_of_first_three(entries[:])
}

parse :: proc(data: string) -> [dynamic]int {
	ids: [dynamic]int
	it := data
	for line in strings.split_lines_iterator(&it) {
		s := strings.trim_space(line)
		if len(s) == 0 {continue}
		v, ok := strconv.parse_int(s)
		if !ok {
			fmt.eprintfln("Invalid line: %q", s)
			os.exit(1)
		}
		append(&ids, v)
	}
	return ids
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

	ids := parse(string(bytes))
	defer delete(ids)

	result1 := part1(ids[:])
	result2 := part2(ids[:])

	elapsed := time.tick_since(start)

	fmt.println("Part 1:", result1)
	fmt.println("Part 2:", result2)
	fmt.printfln("Processing time: %v (%.3f ms)", elapsed, time.duration_milliseconds(elapsed))
}