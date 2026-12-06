package day06

import "core:fmt"
import "core:os"
import "core:testing"
import "core:time"

Graph :: [][dynamic]int

free_graph :: proc(adj: Graph) {
	for &a in adj {delete(a)}
	delete(adj)
}

// Parses "id-n1,n2,..." lines into an adjacency list indexed by light ID.
parse_graph :: proc(data: string) -> Graph {
	// Pass 1: find the largest ID so adjacency can be a flat array.
	max_id := 0
	{
		n, in_num := 0, false
		for i in 0 ..= len(data) {
			c := i < len(data) ? data[i] : '\n'
			if c >= '0' && c <= '9' {
				n = n * 10 + int(c - '0')
				in_num = true
			} else if in_num {
				max_id = max(max_id, n)
				n, in_num = 0, false
			}
		}
	}

	adj := make(Graph, max_id + 1)

	add_edge :: proc(adj: Graph, a, b: int) {
		for x in adj[a] {
			if x == b {return}
		}
		append(&adj[a], b)
		append(&adj[b], a)
	}

	// Pass 2: "id-n1,n2,..." per line; the first number is the light, the rest its wires.
	n, in_num, first, have_first := 0, false, 0, false
	for i in 0 ..= len(data) {
		c := i < len(data) ? data[i] : '\n'
		switch {
		case c >= '0' && c <= '9':
			n = n * 10 + int(c - '0')
			in_num = true
			continue
		case in_num:
			if have_first {
				add_edge(adj, first, n)
			} else {
				first, have_first = n, true
			}
			n, in_num = 0, false
		}
		if c == '\n' {have_first = false}
	}

	return adj
}

// Part 1: lights form an N x N grid; the middle light is the one furthest from
// the border, so run a multi-source BFS from every light with fewer than four
// wires (the border) and pick the light reached last.
middle_light :: proc(adj: Graph) -> int {
	max_id := len(adj) - 1
	dist := make([]int, max_id + 1)
	defer delete(dist)
	queue := make([dynamic]int, 0, max_id + 1)
	defer delete(queue)
	for &d in dist {d = -1}
	for id in 0 ..= max_id {
		deg := len(adj[id])
		if deg > 0 && deg < 4 {
			dist[id] = 0
			append(&queue, id)
		}
	}

	best := -1
	for head := 0; head < len(queue); head += 1 {
		u := queue[head]
		best = u // BFS order: the last light reached is the furthest from the border
		for v in adj[u] {
			if dist[v] < 0 {
				dist[v] = dist[u] + 1
				append(&queue, v)
			}
		}
	}
	return best
}

bfs :: proc(adj: Graph, src: int) -> []int {
	dist := make([]int, len(adj))
	for &d in dist {d = -1}
	queue := make([dynamic]int, 0, len(adj))
	defer delete(queue)
	dist[src] = 0
	append(&queue, src)
	for head := 0; head < len(queue); head += 1 {
		u := queue[head]
		for v in adj[u] {
			if dist[v] < 0 {
				dist[v] = dist[u] + 1
				append(&queue, v)
			}
		}
	}
	return dist
}

Point :: [2]int

// Part 2: embed the grid in the plane, then find the flip/rotation + shift that
// puts lights 1, 2 and 3 on their required coordinates and place `query`.
locate :: proc(adj: Graph, targets: [3]Point, query: int) -> (result: Point, ok: bool) {
	// Corners are the lights with two wires. Taking one as the origin and the
	// corner at distance N-1 as the end of the x axis, x + y = d_origin and
	// (N-1-x) + y = d_other, which gives both coordinates.
	corners: [dynamic]int
	defer delete(corners)
	count := 0
	for id in 0 ..< len(adj) {
		if len(adj[id]) > 0 {count += 1}
		if len(adj[id]) == 2 {append(&corners, id)}
	}
	side := 0
	for side * side < count {side += 1}
	if side * side != count || len(corners) != 4 {return}

	d0 := bfs(adj, corners[0])
	defer delete(d0)
	other := -1
	for c in corners[1:] {
		if d0[c] == side - 1 {other = c}
	}
	if other < 0 {return}
	d1 := bfs(adj, other)
	defer delete(d1)

	pos := make([]Point, len(adj))
	defer delete(pos)
	for id in 0 ..< len(adj) {
		if len(adj[id]) == 0 {continue}
		x := (d0[id] - d1[id] + side - 1) / 2
		pos[id] = {x, d0[id] - x}
	}

	// The eight symmetries of the square as 2x2 matrices (rotations and flips).
	Mat :: [4]int
	mats := [8]Mat{{1, 0, 0, 1}, {0, -1, 1, 0}, {-1, 0, 0, -1}, {0, 1, -1, 0}, {-1, 0, 0, 1}, {1, 0, 0, -1}, {0, 1, 1, 0}, {0, -1, -1, 0}}
	mul :: proc(m: Mat, p: Point) -> Point {
		return {m[0] * p.x + m[1] * p.y, m[2] * p.x + m[3] * p.y}
	}
	for m in mats {
		shift := targets[0] - mul(m, pos[1])
		if mul(m, pos[2]) + shift == targets[1] && mul(m, pos[3]) + shift == targets[2] {
			return mul(m, pos[query]) + shift, true
		}
	}
	return
}

TARGETS :: [3]Point{{47, 30}, {29, 59}, {56, 35}}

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
	adj := parse_graph(string(bytes))
	result1 := middle_light(adj)
	result2, ok := locate(adj, TARGETS, 2026)
	elapsed := time.tick_since(start)
	defer free_graph(adj)

	fmt.println("Part 1:", result1)
	if ok {
		fmt.printfln("Part 2: %d,%d", result2.x, result2.y)
	} else {
		fmt.println("Part 2: no orientation matches lights 1, 2 and 3")
	}
	fmt.printfln("Processing time: %v (%.3f ms)", elapsed, time.duration_milliseconds(elapsed))
}

@(test)
test_example :: proc(t: ^testing.T) {
	adj := parse_graph(`7-8
6-9,8
1-4,6
5-7,6,2
9-2,4
3-1
8-3
`)
	defer free_graph(adj)
	testing.expect_value(t, middle_light(adj), 6)
	p, ok := locate(adj, {{11, 20}, {10, 22}, {12, 20}}, 7)
	testing.expect(t, ok)
	testing.expect_value(t, p, Point{12, 22})
}
