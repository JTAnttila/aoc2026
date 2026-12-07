package day07

import "core:fmt"
import "core:math"
import "core:os"
import "core:strings"
import "core:testing"
import "core:time"

Kind :: enum u8 {
	Absolute, // a is at vec
	Offset, // a is vec from b
	Between, // a is halfway between b and c
}

// One instruction. A location can be mentioned by several instructions, so each
// one is kept as an equation instead of overwriting the location's definition.
Equation :: struct {
	kind:    Kind,
	a, b, c: int, // location ids
	vec:     [2]f64,
}

Puzzle :: struct {
	eqs:   [dynamic]Equation,
	index: map[string]int, // location name -> id
	pos:   [dynamic][2]f64,
	known: [dynamic]bool,
}

free_puzzle :: proc(p: ^Puzzle) {
	delete(p.eqs)
	delete(p.index)
	delete(p.pos)
	delete(p.known)
}

intern :: proc(p: ^Puzzle, name: string) -> int {
	if i, ok := p.index[name]; ok {return i}
	append(&p.pos, [2]f64{})
	append(&p.known, false)
	p.index[name] = len(p.pos) - 1
	return len(p.pos) - 1
}

// Parses an optionally signed integer such as "+17", "-161" or "123".
parse_int :: proc(s: string) -> f64 {
	neg, v := false, 0
	for c in s {
		switch {
		case c == '-':
			neg = true
		case c >= '0' && c <= '9':
			v = v * 10 + int(c - '0')
		}
	}
	return f64(neg ? -v : v)
}

parse_pair :: proc(s: string) -> [2]f64 {
	comma := strings.index_byte(s, ',')
	return {parse_int(s[:comma]), parse_int(s[comma + 1:])}
}

parse :: proc(data: string) -> Puzzle {
	p: Puzzle
	text := data
	for line in strings.split_lines_iterator(&text) {
		// "X is at x,y" | "X is dx,dy from Y" | "X is between Y and Z"
		f: [6]string
		n := 0
		rest := line
		for part in strings.split_iterator(&rest, " ") {
			if n < len(f) {f[n] = part}
			n += 1
		}
		if n < 4 {continue}
		a := intern(&p, f[0])
		switch {
		case f[2] == "at":
			append(&p.eqs, Equation{kind = .Absolute, a = a, vec = parse_pair(f[3])})
		case f[2] == "between" && n >= 6:
			b := intern(&p, f[3])
			c := intern(&p, f[5])
			append(&p.eqs, Equation{kind = .Between, a = a, b = b, c = c})
		case n >= 5:
			b := intern(&p, f[4])
			append(&p.eqs, Equation{kind = .Offset, a = a, b = b, vec = parse_pair(f[2])})
		}
	}
	return p
}

// Forward/backward propagation: whenever an instruction has exactly one unknown
// location left, that location follows directly. Cheap, and settles most of them.
propagate :: proc(p: ^Puzzle) {
	set :: proc(p: ^Puzzle, id: int, v: [2]f64) -> bool {
		if p.known[id] {return false}
		p.pos[id], p.known[id] = v, true
		return true
	}
	for changed := true; changed; {
		changed = false
		for e in p.eqs {
			switch e.kind {
			case .Absolute:
				changed |= set(p, e.a, e.vec)
			case .Offset:
				if p.known[e.b] {changed |= set(p, e.a, p.pos[e.b] + e.vec)}
				if p.known[e.a] {changed |= set(p, e.b, p.pos[e.a] - e.vec)}
			case .Between:
				ka, kb, kc := p.known[e.a], p.known[e.b], p.known[e.c]
				if kb && kc {changed |= set(p, e.a, (p.pos[e.b] + p.pos[e.c]) / 2)}
				if ka && kb {changed |= set(p, e.c, 2 * p.pos[e.a] - p.pos[e.b])}
				if ka && kc {changed |= set(p, e.b, 2 * p.pos[e.a] - p.pos[e.c])}
			}
		}
	}
}

EPS :: 1e-9

// Whatever propagation could not reach is a linear system (cycles of unknowns
// that only pin each other down together). Solve it by Gauss-Jordan elimination
// and accept every location whose value does not depend on a free variable.
solve_linear :: proc(p: ^Puzzle) {
	col := make([]int, len(p.pos)) // location id -> matrix column, -1 if known
	defer delete(col)
	cols := 0
	for id in 0 ..< len(p.pos) {
		if p.known[id] {
			col[id] = -1
		} else {
			col[id] = cols
			cols += 1
		}
	}
	if cols == 0 {return}

	// Rows with at least one unknown; known locations move to the right-hand side.
	width := cols + 2
	rows := 0
	for e in p.eqs {
		if !p.known[e.a] || (e.kind != .Absolute && !p.known[e.b]) || (e.kind == .Between && !p.known[e.c]) {rows += 1}
	}
	m := make([]f64, rows * width)
	defer delete(m)
	r := 0
	for e in p.eqs {
		if p.known[e.a] && (e.kind == .Absolute || p.known[e.b]) && (e.kind != .Between || p.known[e.c]) {continue}
		row := m[r * width:(r + 1) * width]
		rhs: [2]f64
		term :: proc(p: ^Puzzle, col: []int, row: []f64, rhs: ^[2]f64, id: int, k: f64) {
			if col[id] >= 0 {
				row[col[id]] += k
			} else {
				rhs^ -= k * p.pos[id]
			}
		}
		switch e.kind {
		case .Absolute:
			term(p, col, row, &rhs, e.a, 1)
			rhs += e.vec
		case .Offset:
			term(p, col, row, &rhs, e.a, 1)
			term(p, col, row, &rhs, e.b, -1)
			rhs += e.vec
		case .Between:
			term(p, col, row, &rhs, e.a, 2)
			term(p, col, row, &rhs, e.b, -1)
			term(p, col, row, &rhs, e.c, -1)
		}
		row[cols], row[cols + 1] = rhs.x, rhs.y
		r += 1
	}

	// Gauss-Jordan with partial pivoting.
	pivot_row := make([]int, cols) // column -> row holding its pivot, -1 if free
	defer delete(pivot_row)
	for &x in pivot_row {x = -1}
	next := 0
	for c in 0 ..< cols {
		if next >= rows {break}
		best, best_v := -1, EPS
		for i in next ..< rows {
			if v := abs(m[i * width + c]); v > best_v {
				best, best_v = i, v
			}
		}
		if best < 0 {continue}
		if best != next {
			for j in 0 ..< width {
				m[best * width + j], m[next * width + j] = m[next * width + j], m[best * width + j]
			}
		}
		prow := m[next * width:(next + 1) * width]
		inv := 1 / prow[c]
		for j in c ..< width {prow[j] *= inv}
		for i in 0 ..< rows {
			if i == next {continue}
			row := m[i * width:(i + 1) * width]
			f := row[c]
			if f == 0 {continue}
			for j in c ..< width {row[j] -= f * prow[j]}
		}
		pivot_row[c] = next
		next += 1
	}

	// A pivot variable is determined when its row has no free variable left.
	for id in 0 ..< len(p.pos) {
		c := col[id]
		if c < 0 || pivot_row[c] < 0 {continue}
		row := m[pivot_row[c] * width:(pivot_row[c] + 1) * width]
		determined := true
		for j in 0 ..< cols {
			if j != c && abs(row[j]) > EPS {
				determined = false
				break
			}
		}
		if determined {
			p.pos[id] = {row[cols], row[cols + 1]}
			p.known[id] = true
		}
	}
}

lookup :: proc(p: ^Puzzle, name: string) -> (pos: [2]f64, ok: bool) {
	id := p.index[name] or_return
	return p.pos[id], p.known[id]
}

// Part 1 needs only propagation; part 2 falls back to the linear solve if it must.
solve :: proc(data: string) -> (shovel, x: [2]f64, ok1, ok2: bool) {
	p := parse(data)
	defer free_puzzle(&p)
	propagate(&p)
	shovel, ok1 = lookup(&p, "SHOVEL")
	x, ok2 = lookup(&p, "X")
	if !ok2 {
		solve_linear(&p)
		x, ok2 = lookup(&p, "X")
	}
	return
}

format_coord :: proc(v: f64) -> string {
	r := math.round(v)
	if abs(v - r) < 1e-6 {return fmt.tprintf("%d", i64(r))}
	return fmt.tprintf("%v", v)
}

print_result :: proc(label: string, v: [2]f64, ok: bool) {
	if ok {
		fmt.printfln("%s: %s,%s", label, format_coord(v.x), format_coord(v.y))
	} else {
		fmt.printfln("%s: could not be determined", label)
	}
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

	// Timing starts once the file is in memory and ends when the results are ready.
	start := time.tick_now()
	shovel, x, ok1, ok2 := solve(string(bytes))
	elapsed := time.tick_since(start)

	print_result("Part 1", shovel, ok1)
	print_result("Part 2", x, ok2)
	fmt.printfln("Processing time: %v (%.3f ms)", elapsed, time.duration_milliseconds(elapsed))
}

@(test)
test_example :: proc(t: ^testing.T) {
	shovel, _, ok, _ := solve(`A is at 10606,13707
B is +17,-161 from A
C is -91,+60 from D
E is at 10379,13888
G is +0,-0 from H
SHOVEL is between F and C
F is at 9960,13817
D is between E and B
`)
	testing.expect(t, ok)
	testing.expect_value(t, shovel, [2]f64{10185, 13797})
}

// X is only reachable through a cycle of mutually dependent locations.
@(test)
test_linear :: proc(t: ^testing.T) {
	_, x, _, ok := solve(`A is at 0,0
B is +10,+20 from P
M is between P and Q
M is between A and C
C is at 8,4
X is +1,+1 from Q
Q is +2,+0 from B
`)
	// M = (4,2) and Q = P + (12,20), so 2M = 2P + (12,20) gives P = (-2,-8), Q = (10,12).
	testing.expect(t, ok)
	testing.expect_value(t, x, [2]f64{11, 13})
}
