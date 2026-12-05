package day05

import "core:fmt"
import "core:os"
import "core:strconv"
import "core:strings"
import "core:testing"
import "core:time"

Op_Kind :: enum {
	Append, // [A]
	Mul, // [*A]
	Div, // [/A]
	Replace, // [A->B]
	Oct, // [oct]
	Bksp, // [bksp]
}

Op :: struct {
	kind:     Op_Kind,
	n:        u64, // operand of Append / Mul / Div
	pow:      u64, // Append: 10^(digits of A)
	from, to: string, // Replace: digit strings
	simple:   bool, // Replace: both sides are single digits
	from_d, to_d: u64,
}

MAX_PRESSES :: 3
SCREEN_LIMIT :: 9999 // four digits
MAX_OPS :: 64

// Parses "[9] [*9] [1->9] [oct] ..." into ops. Returns the number of ops.
parse_ops :: proc(input: string, ops: ^[MAX_OPS]Op) -> (count: int) {
	i := 0
	for i < len(input) {
		if input[i] != '[' {
			i += 1
			continue
		}
		j := i + 1
		for j < len(input) && input[j] != ']' {j += 1}
		tok := input[i + 1:j]
		i = j + 1
		if count == MAX_OPS || len(tok) == 0 {continue}

		op: Op
		switch {
		case tok == "oct":
			op.kind = .Oct
		case tok == "bksp":
			op.kind = .Bksp
		case tok[0] == '*':
			op.kind = .Mul
			op.n, _ = strconv.parse_u64(tok[1:])
		case tok[0] == '/':
			op.kind = .Div
			op.n, _ = strconv.parse_u64(tok[1:])
		case strings.contains(tok, "->"):
			op.kind = .Replace
			arrow := strings.index(tok, "->")
			op.from = tok[:arrow]
			op.to = tok[arrow + 2:]
			if len(op.from) == 1 && len(op.to) == 1 {
				op.simple = true
				op.from_d = u64(op.from[0] - '0')
				op.to_d = u64(op.to[0] - '0')
			}
		case:
			op.kind = .Append
			op.n, _ = strconv.parse_u64(tok)
			op.pow = 10
			for p := op.n / 10; p > 0; p /= 10 {op.pow *= 10}
		}
		ops[count] = op
		count += 1
	}
	return
}

apply :: proc(op: Op, v: u64) -> u64 {
	switch op.kind {
	case .Append:
		return v * op.pow + op.n
	case .Mul:
		return v * op.n
	case .Div:
		return op.n == 0 ? v : v / op.n
	case .Bksp:
		return v / 10
	case .Oct:
		// Digits of the octal representation, read back as a decimal number.
		r, place: u64 = 0, 1
		for x := v; x > 0; x /= 8 {
			r += (x % 8) * place
			place *= 10
		}
		return r
	case .Replace:
		if op.simple {
			if v == 0 {return op.from_d == 0 ? op.to_d : 0}
			r, place: u64 = 0, 1
			for x := v; x > 0; x /= 10 {
				d := x % 10
				if d == op.from_d {d = op.to_d}
				r += d * place
				place *= 10
			}
			return r
		}
		src: [24]u8
		dst: [128]u8
		digits := strconv.write_uint(src[:], v, 10)
		n := 0
		i := 0
		for i < len(digits) {
			if len(op.from) > 0 && i + len(op.from) <= len(digits) && digits[i:i + len(op.from)] == op.from {
				for c in transmute([]u8)op.to {
					if n < len(dst) {dst[n] = c; n += 1}
				}
				i += len(op.from)
			} else {
				if n < len(dst) {dst[n] = digits[i]; n += 1}
				i += 1
			}
		}
		r, _ := strconv.parse_u64(string(dst[:n]))
		return r
	}
	return v
}

// Sum of every distinct value reachable from 0 in at most `presses` presses.
// A press whose result exceeds `limit` (when non-zero) does nothing.
solve :: proc(input: string, presses: int, limit: u64 = 0) -> u64 {
	ops: [MAX_OPS]Op
	count := parse_ops(input, &ops)
	if limit != 0 {
		return solve_limited(ops[:count], presses, limit)
	}
	return solve_unlimited(ops[:count], presses)
}

// Bounded screen: visited set is a flat array indexed by value, queue is a
// flat array too, so the whole search is allocation-light and hash-free.
solve_limited :: proc(ops: []Op, presses: int, limit: u64) -> u64 {
	seen := make([]bool, limit + 1)
	queue := make([]u32, limit + 1)
	defer delete(seen)
	defer delete(queue)

	seen[0] = true
	head, tail := 0, 1 // queue[0] == 0
	total: u64 = 0
	for _ in 0 ..< presses {
		level_end := tail
		if head == level_end {break}
		for ; head < level_end; head += 1 {
			v := u64(queue[head])
			for &op in ops {
				w := apply(op, v)
				if w > limit || seen[w] {continue}
				seen[w] = true
				total += w
				queue[tail] = u32(w)
				tail += 1
			}
		}
	}
	return total
}

// Few presses, unbounded values: at most 1 + n + n^2 + ... states, so a small
// open-addressing table sized from that bound is enough.
solve_unlimited :: proc(ops: []Op, presses: int) -> u64 {
	n := len(ops)
	bound := 1
	level := 1
	for _ in 0 ..< presses {
		level *= max(n, 1)
		bound += level
	}
	cap := 16
	for cap < bound * 2 {cap *= 2}
	EMPTY :: max(u64)
	table := make([]u64, cap)
	queue := make([]u64, bound)
	defer delete(table)
	defer delete(queue)
	for &e in table {e = EMPTY}
	mask := u64(cap - 1)

	table[0] = 0 // value 0 hashes to slot 0
	queue[0] = 0
	head, tail := 0, 1
	total: u64 = 0
	for _ in 0 ..< presses {
		level_end := tail
		if head == level_end {break}
		for ; head < level_end; head += 1 {
			v := queue[head]
			for &op in ops {
				w := apply(op, v)
				slot := (w * 0x9E3779B97F4A7C15) >> 32 & mask
				for table[slot] != EMPTY && table[slot] != w {
					slot = (slot + 1) & mask
				}
				if table[slot] == w {continue}
				table[slot] = w
				total += w
				queue[tail] = w
				tail += 1
			}
		}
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
	result1 := solve(string(bytes), MAX_PRESSES)
	result2 := solve(string(bytes), max(int), SCREEN_LIMIT)
	elapsed := time.tick_since(start)

	fmt.println("Part 1:", result1)
	fmt.println("Part 2:", result2)
	fmt.printfln("Processing time: %v (%.3f ms)", elapsed, time.duration_milliseconds(elapsed))
}

@(test)
test_buttons :: proc(t: ^testing.T) {
	ops: [MAX_OPS]Op
	n := parse_ops("[9] [*11] [/7] [1->8] [0->8] [oct] [bksp]", &ops)
	testing.expect_value(t, n, 7)
	testing.expect_value(t, apply(ops[0], 0), 9)
	testing.expect_value(t, apply(ops[0], 3), 39)
	testing.expect_value(t, apply(ops[1], 123), 1353)
	testing.expect_value(t, apply(ops[1], 0), 0)
	testing.expect_value(t, apply(ops[2], 118), 16)
	testing.expect_value(t, apply(ops[3], 101), 808)
	testing.expect_value(t, apply(ops[4], 0), 8)
	testing.expect_value(t, apply(ops[5], 123), 173)
	testing.expect_value(t, apply(ops[5], 173), 255)
	testing.expect_value(t, apply(ops[6], 26), 2)
	testing.expect_value(t, apply(ops[6], 2), 0)
	testing.expect_value(t, apply(ops[6], 0), 0)
}

@(test)
test_example :: proc(t: ^testing.T) {
	testing.expect_value(t, solve("[9] [*9] [/2] [1->9] [oct] [bksp]", MAX_PRESSES), 4268)
	testing.expect_value(t, solve("[9] [*9] [/2] [1->9] [oct] [bksp]", max(int), SCREEN_LIMIT), 35332647)
}
