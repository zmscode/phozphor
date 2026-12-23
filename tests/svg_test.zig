//! Every command of a path, in both cases, every case of an arc, and what is refused.

const std = @import("std");
const generator = @import("generator");
const curves = generator.curves;
const svg = generator.svg;
const testing = std.testing;
const Segment = svg.Segment;

fn expectPath(d: []const u8, expected: []const Segment) !void {
    const outline = try testing.allocator.create(svg.Outline);
    defer testing.allocator.destroy(outline);
    try outline.read(d);
    const segments = outline.segments();
    errdefer std.debug.print("{s}\n", .{d});
    try testing.expectEqual(expected.len, segments.len);
    for (expected, segments) |wanted, segment| {
        try testing.expectEqual(std.meta.activeTag(wanted), std.meta.activeTag(segment));
        switch (wanted) {
            .move => |to| try expectPoint(to, segment.move),
            .line => |to| try expectPoint(to, segment.line),
            .quadratic => |by| for (by, segment.quadratic) |a, b| try expectPoint(a, b),
            .cubic => |by| for (by, segment.cubic) |a, b| try expectPoint(a, b),
            .arc => return error.TestUnexpectedArc,
            .close => {},
        }
    }
}

fn expectPoint(expected: svg.Point, actual: svg.Point) !void {
    for (expected, actual) |a, b| try testing.expectApproxEqAbs(a, b, 1e-9);
}

test "M and m, and the lines that follow their first point" {
    try expectPath("M1 2 3 4M5 6m1 1 2 2", &.{
        .{ .move = .{ 1, 2 } }, .{ .line = .{ 3, 4 } }, .close,
        .{ .move = .{ 5, 6 } }, .close,                 .{ .move = .{ 6, 7 } },
        .{ .line = .{ 8, 9 } }, .close,
    });
    // From the start, as there is nowhere else.
    try expectPath("m1 2l1 1z", &.{ .{ .move = .{ 1, 2 } }, .{ .line = .{ 2, 3 } }, .close });
}

test "L, H and V" {
    try expectPath("M1 1L2 3 4 5l1 1H9h-1V8v-2Z", &.{
        .{ .move = .{ 1, 1 } }, .{ .line = .{ 2, 3 } }, .{ .line = .{ 4, 5 } },
        .{ .line = .{ 5, 6 } }, .{ .line = .{ 9, 6 } }, .{ .line = .{ 8, 6 } },
        .{ .line = .{ 8, 8 } }, .{ .line = .{ 8, 6 } }, .close,
    });
}

test "C and S" {
    try expectPath("M1 1C2 2 3 2 4 1c1 1 2 1 3 0Z", &.{
        .{ .move = .{ 1, 1 } },
        .{ .cubic = .{ .{ 2, 2 }, .{ 3, 2 }, .{ 4, 1 } } },
        .{ .cubic = .{ .{ 5, 2 }, .{ 6, 2 }, .{ 7, 1 } } },
        .close,
    });
    // Mirrored after a cubic curve, and where the pen is after anything else.
    try expectPath("M1 1C2 2 3 2 4 1s2-1 3 0S9 9 9 1L0 0S1 1 2 2Q3 3 4 2s1 1 2 2Z", &.{
        .{ .move = .{ 1, 1 } },
        .{ .cubic = .{ .{ 2, 2 }, .{ 3, 2 }, .{ 4, 1 } } },
        .{ .cubic = .{ .{ 5, 0 }, .{ 6, 0 }, .{ 7, 1 } } },
        .{ .cubic = .{ .{ 8, 2 }, .{ 9, 9 }, .{ 9, 1 } } },
        .{ .line = .{ 0, 0 } },
        .{ .cubic = .{ .{ 0, 0 }, .{ 1, 1 }, .{ 2, 2 } } },
        .{ .quadratic = .{ .{ 3, 3 }, .{ 4, 2 } } },
        .{ .cubic = .{ .{ 4, 2 }, .{ 5, 3 }, .{ 6, 4 } } },
        .close,
    });
}

test "Q and T" {
    try expectPath("M0 0Q3 3 6 0t6 0T18 0q1 1 2 0L1 1T5 5C1 1 2 2 3 3t1 1Z", &.{
        .{ .move = .{ 0, 0 } },
        .{ .quadratic = .{ .{ 3, 3 }, .{ 6, 0 } } },
        .{ .quadratic = .{ .{ 9, -3 }, .{ 12, 0 } } },
        .{ .quadratic = .{ .{ 15, 3 }, .{ 18, 0 } } },
        .{ .quadratic = .{ .{ 19, 1 }, .{ 20, 0 } } },
        .{ .line = .{ 1, 1 } },
        .{ .quadratic = .{ .{ 1, 1 }, .{ 5, 5 } } },
        .{ .cubic = .{ .{ 1, 1 }, .{ 2, 2 }, .{ 3, 3 } } },
        .{ .quadratic = .{ .{ 3, 3 }, .{ 4, 4 } } },
        .close,
    });
}

test "Z and z go back to the start, and what is left open is closed" {
    try expectPath("M1 1h2zm1 1h2Zl5 5", &.{
        .{ .move = .{ 1, 1 } }, .{ .line = .{ 3, 1 } }, .close,
        .{ .move = .{ 2, 2 } }, .{ .line = .{ 4, 2 } }, .close,
        .{ .move = .{ 2, 2 } }, .{ .line = .{ 7, 7 } }, .close,
    });
}

test "numbers with nothing between them" {
    try expectPath("M10-5l1.5.5-1-2,3 , 4L1e1+2E-1", &.{
        .{ .move = .{ 10, -5 } },     .{ .line = .{ 11.5, -4.5 } }, .{ .line = .{ 10.5, -6.5 } },
        .{ .line = .{ 13.5, -2.5 } }, .{ .line = .{ 10, 0.2 } },    .close,
    });
}

const ExpectedArc = struct { centre: svg.Point, radii: svg.Point, sweep: f64, to: svg.Point };

/// Checks the arc that comes after a move, and that it starts there and ends where it says.
fn expectArc(d: []const u8, expected: ExpectedArc) !void {
    const outline = try testing.allocator.create(svg.Outline);
    defer testing.allocator.destroy(outline);
    errdefer std.debug.print("{s}\n", .{d});
    try outline.read(d);
    const segments = outline.segments();
    try testing.expectEqual(3, segments.len);
    const arc = segments[1].arc;
    try expectPoint(expected.centre, arc.centre);
    try expectPoint(expected.radii, arc.radii);
    try testing.expectApproxEqAbs(expected.sweep, arc.sweep, 1e-9);
    try expectPoint(expected.to, arc.to);
    const end = arc.start + arc.sweep;
    try expectPoint(segments[0].move, arc.place(.{ @cos(arc.start), @sin(arc.start) }));
    try expectPoint(expected.to, arc.place(.{ @cos(end), @sin(end) }));
}

test "A and a, by their flags" {
    const quarter = std.math.pi / 2.0;
    const radii: svg.Point = .{ 10, 10 };
    const to: svg.Point = .{ 0, 10 };
    // Clockwise is a sweep above zero, as y goes down.
    try expectArc("M10 0A10 10 0 0 1 0 10", .{
        .centre = .{ 0, 0 },
        .radii = radii,
        .sweep = quarter,
        .to = to,
    });
    try expectArc("M10 0A10 10 0 0 0 0 10", .{
        .centre = .{ 10, 10 },
        .radii = radii,
        .sweep = -quarter,
        .to = to,
    });
    try expectArc("M10 0A10 10 0 1 1 0 10", .{
        .centre = .{ 10, 10 },
        .radii = radii,
        .sweep = 3 * quarter,
        .to = to,
    });
    try expectArc("M10 0A10 10 0 1 0 0 10", .{
        .centre = .{ 0, 0 },
        .radii = radii,
        .sweep = -3 * quarter,
        .to = to,
    });
    // Relative, with nothing around the flags.
    try expectArc("M10 0a10 10 0 01-10 10", .{
        .centre = .{ 0, 0 },
        .radii = radii,
        .sweep = quarter,
        .to = to,
    });
    try expectArc("M10 5a10,10,0,10-10,10", .{
        .centre = .{ 0, 5 },
        .radii = radii,
        .sweep = -3 * quarter,
        .to = .{ 0, 15 },
    });
}

test "arcs of an ellipse, turned" {
    const half = std.math.pi;
    try expectArc("M0 -1A2 1 0 0 1 0 1", .{
        .centre = .{ 0, 0 },
        .radii = .{ 2, 1 },
        .sweep = half,
        .to = .{ 0, 1 },
    });
    try expectArc("M0 -1A1 2 90 0 1 0 1", .{
        .centre = .{ 0, 0 },
        .radii = .{ 1, 2 },
        .sweep = half,
        .to = .{ 0, 1 },
    });
    // Along its longer axis, which points down to the right.
    const reach = @sqrt(2.0);
    try expectArc("M-1.4142135623730951 -1.4142135623730951" ++
        "A2 1 45 0 1 1.4142135623730951 1.4142135623730951", .{
        .centre = .{ 0, 0 },
        .radii = .{ 2, 1 },
        .sweep = half,
        .to = .{ reach, reach },
    });
}

test "arcs whose radii are too small, negative or zero, or that go nowhere" {
    // They grow, and keep how they relate.
    try expectArc("M0 0A1 1 0 0 1 0 20", .{
        .centre = .{ 0, 10 },
        .radii = .{ 10, 10 },
        .sweep = std.math.pi,
        .to = .{ 0, 20 },
    });
    try expectArc("M0 0A2 1 0 0 0 0 20", .{
        .centre = .{ 0, 10 },
        .radii = .{ 20, 10 },
        .sweep = -std.math.pi,
        .to = .{ 0, 20 },
    });
    try expectArc("M10 0A-10 -10 0 0 1 0 10", .{
        .centre = .{ 0, 0 },
        .radii = .{ 10, 10 },
        .sweep = std.math.pi / 2.0,
        .to = .{ 0, 10 },
    });
    try expectPath("M1 1A0 5 0 0 1 2 2a5 0 0 0 1 1 1A5 5 0 1 1 3 3Z", &.{
        .{ .move = .{ 1, 1 } }, .{ .line = .{ 2, 2 } }, .{ .line = .{ 3, 3 } }, .close,
    });
}

test "a path that can't be read" {
    const outline = try testing.allocator.create(svg.Outline);
    defer testing.allocator.destroy(outline);
    for ([_]struct { []const u8, svg.Error }{
        .{ "", error.BadCommand },
        .{ "L1 1", error.BadCommand },
        .{ "1 1", error.BadCommand },
        .{ "M1 1Z2", error.BadCommand },
        .{ "M1 1ZZ", error.BadCommand },
        .{ "M1 1B2", error.BadCommand },
        .{ "M1", error.BadNumber },
        .{ "M1 .", error.BadNumber },
        .{ "M1,,1", error.BadNumber },
        .{ "M,1 1", error.BadNumber },
        .{ "M1 1,", error.BadNumber },
        .{ "M1 1,L2 2", error.BadNumber },
        .{ "M1 1A1 1 0 2 0 1 1", error.BadNumber },
        .{ "M1 1e999", error.BadNumber },
        .{ "M1 1 2,L3 3", error.BadNumber },
        .{ "M1 1e2e3", error.BadCommand },
    }) |case| {
        errdefer std.debug.print("{s}\n", .{case[0]});
        try testing.expectError(case[1], outline.read(case[0]));
    }
}

const head = "<svg xmlns=\"http://www.w3.org/2000/svg\" ";
const box = "viewBox=\"0 0 256 256\" ";
const start = head ++ box ++ "fill=\"currentColor\">";

test "a document's paths and their opacity" {
    const document = try svg.readDocument(start ++
        "<path d=\"M1 1\" opacity=\"0.2\"/>\n<path opacity=\"1\" d=\"M2 2\" />" ++
        "<path d=\"M3 3\"/></svg>\n");
    try testing.expectEqual(3, document.paths().len);
    for (document.paths(), [_]svg.Path{
        .{ .d = "M1 1", .opacity = 20 },
        .{ .d = "M2 2", .opacity = 100 },
        .{ .d = "M3 3", .opacity = 100 },
    }) |path, expected| {
        try testing.expectEqualStrings(expected.d, path.d);
        try testing.expectEqual(expected.opacity, path.opacity);
    }
}

test "a document that can't be read" {
    const path = "<path d=\"M0 0h8\"/>";
    const path_nine = path ++ path ++ path ++ path ++ path ++ path ++ path ++ path ++ path;
    comptime std.debug.assert(svg.paths_max == 8);
    for ([_]struct { []const u8, svg.Error }{
        .{ "", error.BadElement },
        .{ start ++ "</svg>", error.NoPaths },
        .{ start ++ path, error.BadElement },
        .{ start ++ path ++ "</svg><svg>", error.BadElement },
        .{ start ++ path_nine ++ "</svg>", error.TooManyPaths },
        .{ start ++ path ++ "<circle r=\"1\"/></svg>", error.BadElement },
        .{ start ++ "<g>" ++ path ++ "</g></svg>", error.BadElement },
        .{ start ++ "<path/></svg>", error.MissingAttribute },
        .{ start ++ "<path d=\"M0 0\" d=\"M0 0\"/></svg>", error.BadAttribute },
        .{ start ++ "<path d=\"M0 0\" fill-rule=\"evenodd\"/></svg>", error.BadAttribute },
        .{ start ++ "<path d=\"M0 0\" transform=\"scale(2)\"/></svg>", error.BadAttribute },
        .{ start ++ "<path d=\"M0 0\" opacity=\"0\"/></svg>", error.BadOpacity },
        .{ start ++ "<path d=\"M0 0\" opacity=\"0.123\"/></svg>", error.BadOpacity },
        .{ start ++ "<path d=\"M0 0\" opacity=\"nan\"/></svg>", error.BadOpacity },
        .{ start ++ "<path d=\"M0 0\" opacity=\"\"/></svg>", error.BadOpacity },
        .{ start ++ "<path d=\"M0 0\" opacity=\"-1\"/></svg>", error.BadOpacity },
        .{ start ++ "<path d=\"M0 0\" opacity=\"1.5\"/></svg>", error.BadOpacity },
        .{ start ++ "<path d=\"M0 0\" opacity=\"1\" opacity=\"1\"/></svg>", error.BadAttribute },
        .{ start ++ "<path d=\"M0 0&#32;\"/></svg>", error.BadAttribute },
        .{ start ++ "<path =\"M0 0\"/></svg>", error.BadAttribute },
        .{ start ++ "<path d=\"M0 0\"opacity=\"1\"/></svg>", error.BadElement },
        .{ start ++ "<path d/></svg>", error.BadElement },
        .{ start ++ "<path d=\"M0 0", error.BadElement },
        .{ start ++ path ++ "</svg>x", error.BadElement },
        .{ head ++ box ++ box ++ "fill=\"currentColor\">" ++ path ++ "</svg>", error.BadAttribute },
        .{ head ++ box ++ "fill=\"red\">" ++ path ++ "</svg>", error.BadAttribute },
        .{ head ++ box ++ ">" ++ path ++ "</svg>", error.MissingAttribute },
        .{ head ++ "viewBox=\"0 0 256 128\">" ++ path ++ "</svg>", error.BadViewBox },
    }) |case| {
        errdefer std.debug.print("{s}\n", .{case[0]});
        try testing.expectError(case[1], svg.readDocument(case[0]));
    }
}

// Checks a path with as many segments as fit, and one more.
test "the longest path" {
    const outline = try testing.allocator.create(svg.Outline);
    defer testing.allocator.destroy(outline);
    // A move, a close, and a line for each number between them.
    var buffer: [8 + 2 * svg.segments_max]u8 = undefined;
    var d: std.ArrayList(u8) = .initBuffer(&buffer);
    d.appendSliceAssumeCapacity("M1 1H");
    for (0..svg.segments_max - 2) |_| d.appendSliceAssumeCapacity("1 ");
    try outline.read(d.items);
    try testing.expectEqual(svg.segments_max, outline.segments().len);
    d.appendSliceAssumeCapacity("1");
    try testing.expectError(error.TooManySegments, outline.read(d.items));
}

const Outlines = struct { segments: svg.Outline, steps: curves.Outline };

// Checks that any text is either refused or becomes closed contours, without a crash. Most of the
// text is made of what paths are, as random bytes would be refused at the first.
test "fuzz paths" {
    const outlines = try testing.allocator.create(Outlines);
    defer testing.allocator.destroy(outlines);
    try testing.fuzz(outlines, fuzzPath, .{});
}

fn fuzzPath(outlines: *Outlines, smith: *testing.Smith) anyerror!void {
    const alphabet = "MmLlHhVvCcSsQqTtAaZz0123456789012345678901.-+e,    x";
    var text: [256]u8 = undefined;
    const length = smith.slice(&text);
    for (text[0..length]) |*byte| byte.* = alphabet[byte.* % alphabet.len];
    if (length > 3) text[0..3].* = "M1 ".*;
    outlines.segments.read(text[0..length]) catch return; // Refusing it is fine.
    const segments = outlines.segments.segments();
    outlines.steps.convert(segments) catch return; // So is this.
    const steps = outlines.steps.steps();
    try testing.expect(steps.len >= segments.len);
    var is_open = false;
    for (steps) |step| {
        try testing.expectEqual(step == .move, !is_open);
        is_open = step != .close;
    }
    try testing.expect(!is_open);
}

// Checks that no document crashes the reader.
test "fuzz documents" {
    try testing.fuzz({}, fuzzDocument, .{});
}

fn fuzzDocument(_: void, smith: *testing.Smith) anyerror!void {
    const parts = [_][]const u8{
        start, "</svg>", "<path", " d=\"M0 0\"", " opacity=\"0.2\"", "/>", " ", "\"", "=", "<svg",
    };
    var text: [1024]u8 = undefined;
    var d: std.ArrayList(u8) = .initBuffer(&text);
    var choices: [8]u8 = undefined;
    const count = smith.slice(&choices);
    for (choices[0..count]) |choice| d.appendSliceAssumeCapacity(parts[choice % parts.len]);
    const document = svg.readDocument(d.items) catch return; // Refusing it is fine.
    try testing.expect(document.paths().len > 0);
}
