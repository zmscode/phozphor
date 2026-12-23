//! Every icon of every weight, through the library itself, against the SVG that it came from.

const std = @import("std");
const generator = @import("generator");
const phozphor = @import("phozphor");
const package = @import("package.zig");
const curves = generator.curves;
const svg = generator.svg;
const testing = std.testing;

/// What `f32` adds to the strays that are allowed.
const slack = 1e-4;
/// Points that are compared along each quadratic curve.
const samples = 8;

// Checks every icon through `find`: how many there are, that each has its SVG's layers, that each
// path is closed contours of finite numbers, and that none strays from its SVG.
test "every icon of every weight is within a tenth of its SVG" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const files = try package.createFiles(arena.allocator());
    const outline = try arena.allocator().create(svg.Outline);
    try testing.expectEqual(1512, phozphor.names.len);
    inline for (comptime std.enums.values(phozphor.Weight)) |weight| {
        var count: usize = 0;
        for (phozphor.names) |name| {
            errdefer std.debug.print("{t} {s}\n", .{ weight, name });
            const path = try generator.createPath(arena.allocator(), @tagName(weight), name);
            const source = files.get(path) orelse return error.FileNotFound;
            const icon = phozphor.find(weight, name) orelse return error.IconNotFound;
            try expectIcon(outline, source, icon);
            count += 1;
        }
        try testing.expectEqual(1512, count);
    }
}

fn expectIcon(outline: *svg.Outline, source: []const u8, icon: phozphor.Icon) !void {
    const document = try svg.readDocument(source);
    try testing.expectEqual(256, icon.side);
    try testing.expectEqual(document.paths_count, icon.layers.len);
    for (document.paths(), icon.layers) |path, layer| {
        const opacity = @as(f32, @floatFromInt(path.opacity)) / 100;
        try testing.expectEqual(opacity, layer.opacity);
        try expectContours(layer.steps);
        try outline.read(path.d);
        try expectClose(outline.segments(), layer.steps);
    }
}

// Checks that each weight declares every icon, in order, from where the last one ended to the end
// of its bytes. `find` goes by `offsets.zig` instead, so a few are compared with what it gives.
test "every icon is declared" {
    inline for (comptime std.enums.values(phozphor.Weight)) |weight| {
        const Icons = switch (weight) {
            .thin => phozphor.thin,
            .light => phozphor.light,
            .regular => phozphor.regular,
            .bold => phozphor.bold,
            .fill => phozphor.fill,
            .duotone => phozphor.duotone,
        };
        for ([_]struct { []const u8, phozphor.Icon }{
            .{ "acorn", Icons.acorn },
            .{ "arrow-left", Icons.arrow_left },
            .{ "export", Icons.@"export" },
            .{ "youtube-logo", Icons.youtube_logo },
        }) |case| {
            const found = phozphor.find(weight, case[0]) orelse return error.IconNotFound;
            try testing.expectEqualDeep(case[1], found);
        }
        try expectDeclarations(@tagName(weight));
    }
    try testing.expectEqual(null, phozphor.find(.regular, "no-such-icon"));
}

fn expectDeclarations(weight: []const u8) !void {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const gpa = arena.allocator();
    const limit: std.Io.Limit = .limited(1024 * 1024);
    const folder = try std.Io.Dir.cwd().openDir(testing.io, "src/icons", .{});
    defer folder.close(testing.io);
    const source_name = try std.fmt.allocPrint(gpa, "{s}.zig", .{weight});
    const source = try folder.readFileAlloc(testing.io, source_name, gpa, limit);
    const bytes_name = try std.fmt.allocPrint(gpa, "{s}.bin", .{weight});
    const bytes = try folder.readFileAlloc(testing.io, bytes_name, gpa, limit);
    var lines = std.mem.splitScalar(u8, source, '\n');
    var count: usize = 0;
    var end: usize = 0;
    // Ends with the file.
    while (lines.next()) |line| {
        const declaration = std.mem.cutPrefix(u8, line, "pub const ") orelse continue;
        const identifier, const rest = std.mem.cut(u8, declaration, " = Packed.icon(") orelse
            return error.TestUnexpectedLine;
        const start, const length = std.mem.cut(u8, rest, ", ") orelse
            return error.TestUnexpectedLine;
        const name = try std.mem.replaceOwned(u8, gpa, phozphor.names[count], "-", "_");
        try testing.expectEqualStrings(name, std.mem.trim(u8, identifier, "@\""));
        try testing.expectEqual(end, try std.fmt.parseInt(usize, start, 10));
        const digits = std.mem.cutSuffix(u8, length, ");") orelse return error.TestUnexpectedLine;
        end += try std.fmt.parseInt(usize, digits, 10);
        count += 1;
    }
    try testing.expectEqual(1512, count);
    try testing.expectEqual(bytes.len, end);
}

// Checks how many quadratic curves a cubic one becomes, and what is refused.
test "curves split until they are close enough" {
    // It goes there, back and there again: one quadratic would stray by sqrt(3)/36 * 400.
    const cubic: curves.Cubic = .{ .{ 0, 0 }, .{ 100, 0 }, .{ 0, 0 }, .{ 100, 0 } };
    try testing.expectEqual(6, try curves.cubicPieces(cubic));
    const straight: curves.Cubic = .{ .{ 0, 0 }, .{ 1, 0 }, .{ 2, 0 }, .{ 3, 0 } };
    try testing.expectEqual(1, try curves.cubicPieces(straight));
    const wild: curves.Cubic = .{ .{ 0, 0 }, .{ 1e6, 0 }, .{ 0, 0 }, .{ 1e6, 0 } };
    try testing.expectError(error.TooManyPieces, curves.cubicPieces(wild));
    const outline = try testing.allocator.create(curves.Outline);
    defer testing.allocator.destroy(outline);
    try testing.expectError(error.OutOfRange, outline.convert(&.{.{ .move = .{ 328, 0 } }}));
}

/// Each contour is a move, its parts and a close, and every number is finite.
fn expectContours(steps: []const phozphor.Step) !void {
    try testing.expect(steps.len > 0);
    var is_open = false;
    for (steps) |step| switch (step) {
        .move => |to| {
            try testing.expect(!is_open);
            is_open = true;
            try expectFinite(to);
        },
        .line => |to| {
            try testing.expect(is_open);
            try expectFinite(to);
        },
        .curve => |by| {
            try testing.expect(is_open);
            for (by) |point| try expectFinite(point);
        },
        .close => {
            try testing.expect(is_open);
            is_open = false;
        },
    };
    try testing.expect(!is_open);
}

fn expectFinite(point: phozphor.Point) !void {
    for (point) |value| try testing.expect(std.math.isFinite(value));
}

fn expectClose(segments: []const svg.Segment, steps: []const phozphor.Step) !void {
    var rest = steps;
    var at: svg.Point = undefined;
    for (segments) |segment| switch (segment) {
        .move, .line => |to| {
            const step = rest[0];
            try testing.expectEqualStrings(@tagName(segment), @tagName(step));
            try expectNear(to, wide(if (step == .move) step.move else step.line));
            at = to;
            rest = rest[1..];
        },
        .quadratic => |by| {
            for (by, rest[0].curve) |a, b| try expectNear(a, wide(b));
            at = by[1];
            rest = rest[1..];
        },
        .cubic => |by| {
            const cubic: curves.Cubic = .{ at, by[0], by[1], by[2] };
            const count = try curves.cubicPieces(cubic);
            var from = at;
            for (rest[0..count], 0..) |step, index| {
                for (0..samples + 1) |sample| {
                    const s = part(sample, samples);
                    const t = (@as(f64, @floatFromInt(index)) + s) / @as(f64, @floatFromInt(count));
                    try expectNear(curves.cubicAt(cubic, t), quadraticAt(from, step.curve, s));
                }
                from = wide(step.curve[1]);
            }
            at = by[2];
            rest = rest[count..];
        },
        .arc => |arc| {
            const count = try curves.arcPieces(arc);
            var from = at;
            for (rest[0..count], 0..) |step, index| {
                for (0..samples + 1) |sample| {
                    const s = part(sample, samples);
                    const along = (@as(f64, @floatFromInt(index)) + s) /
                        @as(f64, @floatFromInt(count));
                    try expectOnArc(arc, along, quadraticAt(from, step.curve, s));
                }
                from = wide(step.curve[1]);
            }
            try expectNear(arc.to, from);
            at = arc.to;
            rest = rest[count..];
        },
        .close => {
            try testing.expectEqual(.close, std.meta.activeTag(rest[0]));
            rest = rest[1..];
        },
    };
    try testing.expectEqual(0, rest.len);
}

/// Compares the point with the closest of the arc's in the same direction from its centre, which
/// must be about as far along it.
fn expectOnArc(arc: svg.Arc, along: f64, point: svg.Point) !void {
    const x = point[0] - arc.centre[0];
    const y = point[1] - arc.centre[1];
    const angle = std.math.atan2(
        (arc.cos * y - arc.sin * x) / arc.radii[1],
        (arc.cos * x + arc.sin * y) / arc.radii[0],
    );
    try expectNear(arc.place(.{ @cos(angle), @sin(angle) }), point);
    const apart = angle - (arc.start + arc.sweep * along);
    const wrapped = apart - std.math.tau * @round(apart / std.math.tau);
    const radius = @min(arc.radii[0], arc.radii[1]);
    // Small arcs are rounded by more of their radius.
    try testing.expect(@abs(wrapped) < 0.05 + 0.02 / radius);
}

fn expectNear(expected: svg.Point, actual: svg.Point) !void {
    const strays = std.math.hypot(expected[0] - actual[0], expected[1] - actual[1]);
    if (!(strays <= curves.strays_max + slack)) {
        std.debug.print("{any} is {d} from {any}\n", .{ actual, strays, expected });
        return error.StraysTooFar;
    }
}

fn quadraticAt(from: svg.Point, curve: [2]phozphor.Point, t: f64) svg.Point {
    const s = 1 - t;
    const control = wide(curve[0]);
    const to = wide(curve[1]);
    var point: svg.Point = undefined;
    for (&point, 0..) |*value, axis| {
        value.* = s * s * from[axis] + 2 * s * t * control[axis] + t * t * to[axis];
    }
    return point;
}

fn wide(point: phozphor.Point) svg.Point {
    return .{ point[0], point[1] };
}

fn part(index: usize, count: usize) f64 {
    return @as(f64, @floatFromInt(index)) / @as(f64, @floatFromInt(count));
}
