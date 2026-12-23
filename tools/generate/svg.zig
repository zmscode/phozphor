//! Reads one of Phosphor's SVG files: filled paths in a square of 256, each with an opacity.
//! Anything else is an error, so that no icon comes out half drawn.
//!
//! The grammar and the arcs follow chapter 9 and appendix B.2 of SVG 2.

const std = @import("std");
const assert = std.debug.assert;

pub const Point = [2]f64;

/// Part of a path, with every point absolute.
pub const Segment = union(enum) {
    move: Point,
    line: Point,
    /// The control point, then the end.
    quadratic: [2]Point,
    /// Both control points, then the end.
    cubic: [3]Point,
    arc: Arc,
    close,
};

/// Part of an ellipse, from the angle `start` through `sweep`.
pub const Arc = struct {
    centre: Point,
    radii: Point,
    /// Of the angle that the ellipse is turned by.
    cos: f64,
    sin: f64,
    start: f64,
    sweep: f64,
    to: Point,

    /// Where a point of the unit circle, or near it, goes on the ellipse.
    pub fn place(arc: Arc, unit: Point) Point {
        assert(@abs(unit[0]) <= 2);
        assert(@abs(unit[1]) <= 2);
        const x = unit[0] * arc.radii[0];
        const y = unit[1] * arc.radii[1];
        return .{
            arc.centre[0] + arc.cos * x - arc.sin * y,
            arc.centre[1] + arc.sin * x + arc.cos * y,
        };
    }
};

pub const Path = struct {
    d: []const u8,
    /// In hundredths.
    opacity: u8,
};

pub const Error = error{
    BadAttribute,
    BadCommand,
    BadElement,
    BadNumber,
    BadOpacity,
    BadViewBox,
    MissingAttribute,
    NoPaths,
    TooManyPaths,
    TooManySegments,
};

/// Phosphor's icons have three at most.
pub const paths_max = 8;
/// In a path. Phosphor's longest has fewer than 200.
pub const segments_max = 1024;
/// Far outside the square, and small enough that no sum of them loses its hundredths.
const number_max = 1e6;

pub const Document = struct {
    paths_buffer: [paths_max]Path = undefined,
    paths_count: usize = 0,

    pub fn paths(document: *const Document) []const Path {
        assert(document.paths_count <= paths_max);
        return document.paths_buffer[0..document.paths_count];
    }
};

/// Reads a file's elements, and takes only those attributes that it knows.
pub fn readDocument(source: []const u8) Error!Document {
    var document: Document = .{};
    var xml: Xml = .{ .rest = source };
    xml.skipSpace();
    if (!xml.take("<svg")) return error.BadElement;
    try readHeader(&xml);
    xml.skipSpace();
    // Ends as each turn takes a path from `rest`, or fails.
    while (!xml.take("</svg>")) {
        if (!xml.take("<path")) return error.BadElement;
        if (document.paths_count == paths_max) return error.TooManyPaths;
        document.paths_buffer[document.paths_count] = try readPathElement(&xml);
        document.paths_count += 1;
        xml.skipSpace();
    }
    xml.skipSpace();
    if (xml.rest.len > 0) return error.BadElement;
    if (document.paths_count == 0) return error.NoPaths;
    assert(xml.rest.len < source.len);
    assert(document.paths_count <= paths_max);
    return document;
}

const Expected = struct { name: []const u8, value: []const u8, otherwise: Error };

/// What every file has, once each and in any order.
const header = [_]Expected{
    .{ .name = "xmlns", .value = "http://www.w3.org/2000/svg", .otherwise = error.BadAttribute },
    .{ .name = "viewBox", .value = "0 0 256 256", .otherwise = error.BadViewBox },
    .{ .name = "fill", .value = "currentColor", .otherwise = error.BadAttribute },
};

fn readHeader(xml: *Xml) Error!void {
    const length = xml.rest.len;
    var seen: [header.len]bool = @splat(false);
    // Ends as each turn takes an attribute, or fails.
    while (!xml.take(">")) {
        const attribute = try xml.attribute();
        const index = for (header, 0..) |expected, index| {
            if (std.mem.eql(u8, attribute.name, expected.name)) break index;
        } else return error.BadAttribute;
        if (seen[index]) return error.BadAttribute;
        seen[index] = true;
        const expected = header[index];
        if (!std.mem.eql(u8, attribute.value, expected.value)) return expected.otherwise;
    }
    for (seen) |is_seen| if (!is_seen) return error.MissingAttribute;
    assert(length > header[0].value.len);
    assert(xml.rest.len < length);
}

fn readPathElement(xml: *Xml) Error!Path {
    const length = xml.rest.len;
    var d: ?[]const u8 = null;
    var opacity: ?u8 = null;
    // Ends as each turn takes an attribute, or fails.
    while (!xml.take("/>")) {
        const attribute = try xml.attribute();
        if (std.mem.eql(u8, attribute.name, "d")) {
            if (d != null) return error.BadAttribute;
            d = attribute.value;
        } else if (std.mem.eql(u8, attribute.name, "opacity")) {
            if (opacity != null) return error.BadAttribute;
            opacity = try readOpacity(attribute.value);
        } else return error.BadAttribute;
    }
    assert(xml.rest.len < length);
    if (opacity) |hundredths| assert(hundredths <= 100);
    return .{ .d = d orelse return error.MissingAttribute, .opacity = opacity orelse 100 };
}

/// Only whole hundredths, as the packed icons hold no more.
fn readOpacity(text: []const u8) Error!u8 {
    const value = std.fmt.parseFloat(f64, text) catch return error.BadOpacity;
    if (!(value > 0 and value <= 1)) return error.BadOpacity;
    const hundredths = @round(value * 100);
    if (@abs(value * 100 - hundredths) > 1e-9 or hundredths < 1) return error.BadOpacity;
    assert(hundredths <= 100);
    return @intFromFloat(hundredths);
}

const Xml = struct {
    rest: []const u8,

    const Attribute = struct { name: []const u8, value: []const u8 };

    fn skipSpace(xml: *Xml) void {
        xml.rest = std.mem.trimStart(u8, xml.rest, " \t\r\n");
    }

    fn take(xml: *Xml, text: []const u8) bool {
        xml.rest = std.mem.cutPrefix(u8, xml.rest, text) orelse return false;
        return true;
    }

    fn attribute(xml: *Xml) Error!Attribute {
        const length = xml.rest.len;
        xml.skipSpace();
        if (xml.rest.len == length) return error.BadElement; // Space comes before each.
        const name, const after = std.mem.cut(u8, xml.rest, "=\"") orelse return error.BadElement;
        for (name) |byte| if (!std.ascii.isAlphabetic(byte)) return error.BadAttribute;
        if (name.len == 0) return error.BadAttribute;
        const value, xml.rest = std.mem.cutScalar(u8, after, '"') orelse return error.BadElement;
        // Entities aren't read.
        if (std.mem.findAny(u8, value, "&<") != null) return error.BadAttribute;
        // Space is allowed before the end of an element.
        const trimmed = std.mem.trimStart(u8, xml.rest, " \t\r\n");
        if (trimmed.len > 0 and (trimmed[0] == '>' or trimmed[0] == '/')) xml.rest = trimmed;
        assert(name.len > 0);
        assert(xml.rest.len < length); // So that the loops over attributes end.
        return .{ .name = name, .value = value };
    }
};

/// A path's segments. Each contour is a move, its parts and a close: a fill closes those left open,
/// and what follows a close without a move starts where the last contour did.
pub const Outline = struct {
    segments_buffer: [segments_max]Segment = undefined,
    segments_count: usize = 0,

    pub fn segments(outline: *const Outline) []const Segment {
        assert(outline.segments_count <= segments_max);
        return outline.segments_buffer[0..outline.segments_count];
    }

    fn add(outline: *Outline, segment: Segment) error{TooManySegments}!void {
        assert(outline.segments_count > 0 or segment == .move);
        if (outline.segments_count == segments_max) return error.TooManySegments;
        outline.segments_buffer[outline.segments_count] = segment;
        outline.segments_count += 1;
    }

    /// Reads the `d` of a path, in place of what was there.
    pub fn read(outline: *Outline, d: []const u8) Error!void {
        outline.segments_count = 0;
        var pen: Pen = .{ .outline = outline };
        var reader: Reader = .{ .rest = d };
        var command: ?u8 = null;
        // Ends as each turn reads a command or a number, or fails.
        while (!reader.isDone()) {
            if (reader.command()) |next| {
                if (command == null and next != 'M' and next != 'm') return error.BadCommand;
                command = next;
            } else switch (command orelse return error.BadCommand) {
                // More numbers go on with the same, and after a move with lines.
                'M' => command = 'L',
                'm' => command = 'l',
                'Z', 'z' => return error.BadCommand,
                else => {},
            }
            try pen.draw(command.?, &reader); // It was set above, or this returned.
        }
        if (pen.is_open) try outline.add(.close);
        if (outline.segments_count == 0) return error.BadCommand;
        assert(outline.segments()[0] == .move);
        assert(outline.segments()[outline.segments_count - 1] == .close);
    }
};

const Reader = struct {
    rest: []const u8,
    /// One comma may come between two numbers, and nowhere else.
    is_after_number: bool = false,

    fn skipSpace(reader: *Reader) void {
        reader.rest = std.mem.trimStart(u8, reader.rest, " \t\r\n");
    }

    fn isDone(reader: *Reader) bool {
        reader.skipSpace();
        return reader.rest.len == 0;
    }

    fn command(reader: *Reader) ?u8 {
        reader.skipSpace();
        const length = reader.rest.len;
        if (length == 0 or !std.ascii.isAlphabetic(reader.rest[0])) return null;
        const letter = reader.rest[0];
        reader.rest = reader.rest[1..];
        reader.is_after_number = false;
        assert(reader.rest.len + 1 == length);
        return letter;
    }

    fn skipToNumber(reader: *Reader) void {
        reader.skipSpace();
        if (!reader.is_after_number) return;
        reader.rest = std.mem.cutPrefix(u8, reader.rest, ",") orelse return;
        reader.skipSpace();
    }

    /// One digit, which needs nothing between it and the next number.
    fn flag(reader: *Reader) error{BadNumber}!bool {
        reader.skipToNumber();
        const length = reader.rest.len;
        if (length == 0) return error.BadNumber;
        const digit = reader.rest[0];
        if (digit != '0' and digit != '1') return error.BadNumber;
        reader.rest = reader.rest[1..];
        reader.is_after_number = true;
        assert(reader.rest.len + 1 == length);
        return digit == '1';
    }

    /// It ends where another can start: at a sign, or at a second point.
    fn number(reader: *Reader) error{BadNumber}!f64 {
        reader.skipToNumber();
        const length = reader.rest.len;
        var end: usize = 0; // One past the number's last byte.
        var has_point = false;
        var has_exponent = false;
        for (reader.rest, 0..) |byte, i| {
            const is_after_e = i > 0 and std.ascii.toLower(reader.rest[i - 1]) == 'e';
            switch (byte) {
                '0'...'9' => {},
                '+', '-' => if (i > 0 and !is_after_e) break,
                '.' => {
                    if (has_point or has_exponent) break;
                    has_point = true;
                },
                'e', 'E' => {
                    if (has_exponent) break;
                    has_exponent = true;
                },
                else => break,
            }
            end = i + 1;
        }
        const value = std.fmt.parseFloat(f64, reader.rest[0..end]) catch return error.BadNumber;
        // Also refuses infinity.
        if (@abs(value) > number_max) return error.BadNumber;
        reader.rest = reader.rest[end..];
        reader.is_after_number = true;
        assert(reader.rest.len < length); // So that `Outline.read` ends.
        assert(@abs(value) <= number_max); // Which nan isn't.
        return value;
    }

    fn point(reader: *Reader, from: Point) error{BadNumber}!Point {
        const x = try reader.number();
        return .{ from[0] + x, from[1] + try reader.number() };
    }

    fn ends(reader: *Reader, from: Point) error{BadNumber}!Ends {
        const radii: Point = .{ @abs(try reader.number()), @abs(try reader.number()) };
        const turn = std.math.degreesToRadians(try reader.number());
        const is_large = try reader.flag();
        const is_clockwise = try reader.flag();
        const to = try reader.point(from);
        assert(reader.is_after_number);
        assert(@abs(turn) <= number_max);
        return .{
            .radii = radii,
            .turn = turn,
            .is_large = is_large,
            .is_clockwise = is_clockwise,
            .to = to,
        };
    }
};

/// Where a path is, as its commands go on from each other.
const Pen = struct {
    outline: *Outline,
    at: Point = .{ 0, 0 },
    start: Point = .{ 0, 0 },
    /// Whether a contour has begun and isn't closed.
    is_open: bool = false,
    /// The control point that a smooth curve mirrors, if the last command was a curve of its kind.
    cubic: ?Point = null,
    quadratic: ?Point = null,

    fn draw(pen: *Pen, command: u8, reader: *Reader) Error!void {
        assert(std.ascii.isAlphabetic(command));
        assert(!pen.is_open or pen.outline.segments_count > 0);
        assert(pen.cubic == null or pen.quadratic == null);
        const from: Point = if (std.ascii.isLower(command)) pen.at else .{ 0, 0 };
        const kind = std.ascii.toUpper(command);
        const before = pen.*;
        pen.cubic = null;
        pen.quadratic = null;
        if (!pen.is_open and kind != 'M' and kind != 'Z') {
            try pen.outline.add(.{ .move = pen.at });
            pen.is_open = true;
        }
        switch (kind) {
            'M' => {
                if (pen.is_open) try pen.outline.add(.close);
                pen.at = try reader.point(from);
                pen.start = pen.at;
                pen.is_open = true;
                try pen.outline.add(.{ .move = pen.at });
            },
            'L' => try pen.lineTo(try reader.point(from)),
            'H' => try pen.lineTo(.{ from[0] + try reader.number(), pen.at[1] }),
            'V' => try pen.lineTo(.{ pen.at[0], from[1] + try reader.number() }),
            'C' => {
                const first = try reader.point(from);
                const second = try reader.point(from);
                try pen.cubicTo(first, second, try reader.point(from));
            },
            'S' => {
                const second = try reader.point(from);
                try pen.cubicTo(pen.mirrored(before.cubic), second, try reader.point(from));
            },
            'Q' => {
                const control = try reader.point(from);
                try pen.quadraticTo(control, try reader.point(from));
            },
            'T' => try pen.quadraticTo(pen.mirrored(before.quadratic), try reader.point(from)),
            'A' => try pen.arcTo(try reader.ends(from)),
            'Z' => {
                if (!pen.is_open) return error.BadCommand;
                pen.at = pen.start;
                pen.is_open = false;
                try pen.outline.add(.close);
            },
            else => return error.BadCommand,
        }
    }

    /// The control point on the other side, or where the pen is without one.
    fn mirrored(pen: *const Pen, control: ?Point) Point {
        assert(pen.is_open);
        const its = control orelse return pen.at;
        return .{ 2 * pen.at[0] - its[0], 2 * pen.at[1] - its[1] };
    }

    fn lineTo(pen: *Pen, to: Point) error{TooManySegments}!void {
        assert(pen.is_open);
        pen.at = to;
        try pen.outline.add(.{ .line = to });
    }

    fn cubicTo(pen: *Pen, first: Point, second: Point, to: Point) error{TooManySegments}!void {
        assert(pen.is_open);
        assert(pen.cubic == null); // `draw` took it.
        pen.at = to;
        pen.cubic = second;
        try pen.outline.add(.{ .cubic = .{ first, second, to } });
    }

    fn quadraticTo(pen: *Pen, control: Point, to: Point) error{TooManySegments}!void {
        assert(pen.is_open);
        assert(pen.quadratic == null); // `draw` took it.
        pen.at = to;
        pen.quadratic = control;
        try pen.outline.add(.{ .quadratic = .{ control, to } });
    }

    /// The arc from where the pen is: appendix B.2.4, whose steps these are.
    fn arcTo(pen: *Pen, ends: Ends) error{TooManySegments}!void {
        assert(pen.is_open);
        assert(ends.radii[0] >= 0);
        assert(ends.radii[1] >= 0);
        const from = pen.at;
        const to = ends.to;
        // The same point, but for how the additions rounded: B.2.5 leaves the arc out.
        if (std.math.hypot(from[0] - to[0], from[1] - to[1]) < 1e-9) return;
        if (ends.radii[0] == 0 or ends.radii[1] == 0) return pen.lineTo(to);
        const cos = @cos(ends.turn);
        const sin = @sin(ends.turn);
        // Step 1: the middle between the ends is the origin, and the axes are the arc's.
        const half: Point = .{ (from[0] - to[0]) / 2, (from[1] - to[1]) / 2 };
        const x = cos * half[0] + sin * half[1];
        const y = -sin * half[0] + cos * half[1];
        // B.2.5: radii that are too small grow until the ends are on the arc.
        const reach = @max(std.math.hypot(x / ends.radii[0], y / ends.radii[1]), 1);
        const rx = ends.radii[0] * reach;
        const ry = ends.radii[1] * reach;
        // Step 2: the centre, by those axes.
        const under = square(rx * y) + square(ry * x);
        const size = @sqrt(@max(square(rx * ry) - under, 0) / under);
        const sign: f64 = if (ends.is_large == ends.is_clockwise) -1 else 1;
        const centre: Point = .{ sign * size * rx * y / ry, -sign * size * ry * x / rx };
        // Step 4: the angles.
        const start = std.math.atan2((y - centre[1]) / ry, (x - centre[0]) / rx);
        const end = std.math.atan2((-y - centre[1]) / ry, (-x - centre[0]) / rx);
        var sweep = end - start;
        if (ends.is_clockwise and sweep < 0) sweep += std.math.tau;
        if (!ends.is_clockwise and sweep > 0) sweep -= std.math.tau;
        pen.at = to;
        try pen.outline.add(.{
            .arc = .{
                // Step 3: the centre, back by the axes of the square.
                .centre = .{
                    cos * centre[0] - sin * centre[1] + (from[0] + to[0]) / 2,
                    sin * centre[0] + cos * centre[1] + (from[1] + to[1]) / 2,
                },
                .radii = .{ rx, ry },
                .cos = cos,
                .sin = sin,
                .start = start,
                .sweep = sweep,
                .to = to,
            },
        });
    }
};

/// An arc as a path gives it.
const Ends = struct { radii: Point, turn: f64, is_large: bool, is_clockwise: bool, to: Point };

fn square(value: f64) f64 {
    return value * value;
}
