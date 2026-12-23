//! A small picture in memory that icons can be drawn on: a sink for `Icon.draw`, and a close to
//! exact fill by the non-zero rule.

const std = @import("std");
const assert = std.debug.assert;

const Point = [2]f32;

pub const Canvas = struct {
    width: usize,
    height: usize,
    /// How much ink each pixel has, from 0 to 1, by rows from the top.
    pixels: []f32,
    /// Where the icon goes, and how much larger than its own units it is.
    origin: Point = .{ 0, 0 },
    scale: f32 = 1,

    lines: [lines_max]Line = undefined,
    lines_count: usize = 0,
    start: Point = .{ 0, 0 },
    at: Point = .{ 0, 0 },

    const Line = struct { from: Point, to: Point };
    const lines_max = 8192;
    const crossings_max = 256;
    /// Straight lines that a curve becomes.
    const curve_lines = 16;
    /// Lines across each row of pixels that are filled exactly.
    const scans = 8;

    pub fn init(width: usize, height: usize, pixels: []f32) Canvas {
        assert(pixels.len == width * height);
        assert(width > 0);
        @memset(pixels, 0);
        return .{ .width = width, .height = height, .pixels = pixels };
    }

    pub fn moveTo(canvas: *Canvas, to: Point) void {
        canvas.start = canvas.placed(to);
        canvas.at = canvas.start;
    }

    pub fn lineTo(canvas: *Canvas, to: Point) error{TooManyLines}!void {
        try canvas.add(canvas.placed(to));
    }

    pub fn curveTo(canvas: *Canvas, control: Point, end: Point) error{TooManyLines}!void {
        assert(canvas.scale > 0);
        const a = canvas.at;
        const b = canvas.placed(control);
        const c = canvas.placed(end);
        for (1..curve_lines + 1) |index| {
            const t = @as(f32, @floatFromInt(index)) / curve_lines;
            const s = 1 - t;
            var to: Point = undefined;
            for (&to, a, b, c) |*value, p, q, r| {
                value.* = s * s * p + 2 * s * t * q + t * t * r;
            }
            try canvas.add(to);
        }
        assert(@abs(canvas.at[0] - c[0]) <= 0.01);
        assert(@abs(canvas.at[1] - c[1]) <= 0.01);
    }

    pub fn close(canvas: *Canvas) error{TooManyLines}!void {
        try canvas.add(canvas.start);
    }

    fn placed(canvas: *const Canvas, point: Point) Point {
        return .{
            canvas.origin[0] + point[0] * canvas.scale,
            canvas.origin[1] + point[1] * canvas.scale,
        };
    }

    fn add(canvas: *Canvas, to: Point) error{TooManyLines}!void {
        assert(std.math.isFinite(to[0]));
        assert(std.math.isFinite(to[1]));
        if (canvas.lines_count == lines_max) return error.TooManyLines;
        canvas.lines[canvas.lines_count] = .{ .from = canvas.at, .to = to };
        canvas.lines_count += 1;
        canvas.at = to;
    }

    /// Fills what was drawn since the last fill, over what is there.
    pub fn fill(canvas: *Canvas, opacity: f32) error{TooManyCrossings}!void {
        assert(opacity > 0);
        assert(opacity <= 1);
        for (0..canvas.height) |y| {
            const top: f32 = @floatFromInt(y);
            const row = canvas.pixels[y * canvas.width ..][0..canvas.width];
            var left: usize = 0;
            // Each turn takes a tile of the row.
            while (left < row.len) : (left += tile_width) {
                const part = row[left..@min(left + tile_width, row.len)];
                var cover: [tile_width]f32 = @splat(0);
                for (0..scans) |scan| {
                    const middle = (@as(f32, @floatFromInt(scan)) + 0.5) / scans;
                    try canvas.coverScan(top + middle, @floatFromInt(left), cover[0..part.len]);
                }
                for (part, cover[0..part.len]) |*pixel, sum| {
                    const ink = @min(sum / scans, 1) * opacity;
                    pixel.* += (1 - pixel.*) * ink;
                }
            }
        }
        canvas.lines_count = 0;
    }

    const tile_width = 512;
    const Crossing = struct { x: f32, winding: i32 };

    /// Adds how much of each pixel is inside, along a line across.
    fn coverScan(
        canvas: *const Canvas,
        y: f32,
        left: f32,
        cover: []f32,
    ) error{TooManyCrossings}!void {
        var crossings: [crossings_max]Crossing = undefined;
        var count: usize = 0;
        for (canvas.lines[0..canvas.lines_count]) |line| {
            const is_down = line.from[1] <= y and line.to[1] > y;
            const is_up = line.to[1] <= y and line.from[1] > y;
            if (!is_down and !is_up) continue;
            if (count == crossings_max) return error.TooManyCrossings;
            const t = (y - line.from[1]) / (line.to[1] - line.from[1]);
            crossings[count] = .{
                .x = line.from[0] + t * (line.to[0] - line.from[0]) - left,
                .winding = if (is_down) 1 else -1,
            };
            count += 1;
        }
        std.mem.sort(Crossing, crossings[0..count], {}, struct {
            fn isBefore(_: void, a: Crossing, b: Crossing) bool {
                return a.x < b.x;
            }
        }.isBefore);
        assert(count % 2 == 0); // As every contour is closed.
        var winding: i32 = 0;
        for (crossings[0..count], 0..) |crossing, index| {
            if (winding != 0) coverSpan(crossings[index - 1].x, crossing.x, cover);
            winding += crossing.winding;
        }
        assert(winding == 0);
    }

    fn coverSpan(from: f32, to: f32, cover: []f32) void {
        const width: f32 = @floatFromInt(cover.len);
        assert(from <= to);
        const start = std.math.clamp(from, 0, width);
        const end = std.math.clamp(to, 0, width);
        if (end <= start) return;
        const first: usize = @intFromFloat(start);
        const last: usize = @intFromFloat(@ceil(end));
        assert(first < last);
        assert(last <= cover.len);
        for (cover[first..last], first..) |*sum, x| {
            const pixel: f32 = @floatFromInt(x);
            sum.* += @max(@min(end, pixel + 1) - @max(start, pixel), 0);
        }
    }
};

// Draws a curve, larger and to one side, and compares what it covers with its true area.
test "a curve that is placed" {
    var pixels: [32 * 16]f32 = undefined;
    var canvas: Canvas = .init(32, 16, &pixels);
    canvas.origin = .{ 10, 2 };
    canvas.scale = 4;
    // Two thirds of the box around it: 3 by 3, and 16 times larger.
    canvas.moveTo(.{ 0, 0 });
    try canvas.curveTo(.{ 1.5, 6 }, .{ 3, 0 });
    try canvas.close();
    try canvas.fill(1);
    var total: f32 = 0;
    for (pixels) |ink| total += ink;
    try std.testing.expectApproxEqAbs(96, total, 0.5);
    try std.testing.expectEqual(1, pixels[3 * 32 + 16]);
    try std.testing.expectEqual(0, pixels[1 * 32 + 16]);
    try std.testing.expectEqual(0, pixels[3 * 32 + 9]);
}

test "a square with a hole, and half a pixel" {
    var pixels: [16]f32 = undefined;
    var canvas: Canvas = .init(4, 4, &pixels);
    // The hole winds the other way.
    for ([_][4]Point{
        .{ .{ 0, 0 }, .{ 4, 0 }, .{ 4, 3.5 }, .{ 0, 3.5 } },
        .{ .{ 1, 1 }, .{ 1, 2 }, .{ 2, 2 }, .{ 2, 1 } },
    }) |corners| {
        canvas.moveTo(corners[0]);
        for (corners[1..]) |corner| try canvas.lineTo(corner);
        try canvas.close();
    }
    try canvas.fill(0.5);
    try std.testing.expectEqual(0.5, pixels[0]);
    try std.testing.expectEqual(0, pixels[5]);
    try std.testing.expectEqual(0.25, pixels[13]);
}
