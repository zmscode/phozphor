//! Turns the segments of a path into moves, lines and quadratic curves, in whole hundredths, that
//! stray at most `strays_max` from it.

const std = @import("std");
const svg = @import("svg.zig");
const assert = std.debug.assert;
const Point = svg.Point;

/// In hundredths. Phosphor's own numbers have two decimals at most, so they stay exact.
pub const Rounded = [2]i16;

pub const Step = union(enum) {
    move: Rounded,
    line: Rounded,
    /// The control point, then the end.
    curve: [2]Rounded,
    close,
};

pub const Error = error{ OutOfRange, TooManyPieces, TooManySteps };

/// How far a curve may stray from Phosphor's, in units of the 256.
pub const strays_max = 0.1;
/// Rounding moves each point at most half a hundredth along each axis, and a curve no further.
const rounding_max = 0.005 * @sqrt(2.0);
const split_strays_max = strays_max - rounding_max;
/// Curves that one curve may become. Phosphor's need far fewer.
const pieces_max = 64;

/// In a path. Phosphor's longest has fewer than 200.
pub const steps_max = 4096;

pub const Outline = struct {
    steps_buffer: [steps_max]Step = undefined,
    steps_count: usize = 0,

    pub fn steps(outline: *const Outline) []const Step {
        assert(outline.steps_count <= steps_max);
        return outline.steps_buffer[0..outline.steps_count];
    }

    fn add(outline: *Outline, step: Step) error{TooManySteps}!void {
        if (outline.steps_count == steps_max) return error.TooManySteps;
        outline.steps_buffer[outline.steps_count] = step;
        outline.steps_count += 1;
    }

    fn addCurve(outline: *Outline, curve: [2]Point) error{ OutOfRange, TooManySteps }!void {
        try outline.add(.{ .curve = .{ try rounded(curve[0]), try rounded(curve[1]) } });
    }

    /// Turns the segments that `svg.Outline.read` gives into steps, in place of what was there.
    pub fn convert(outline: *Outline, segments: []const svg.Segment) Error!void {
        assert(segments.len > 0);
        assert(segments[0] == .move);
        outline.steps_count = 0;
        var at: Point = .{ 0, 0 };
        for (segments) |segment| switch (segment) {
            .move => |to| {
                try outline.add(.{ .move = try rounded(to) });
                at = to;
            },
            .line => |to| {
                try outline.add(.{ .line = try rounded(to) });
                at = to;
            },
            .quadratic => |by| {
                try outline.addCurve(by);
                at = by[1];
            },
            .cubic => |by| {
                const cubic: Cubic = .{ at, by[0], by[1], by[2] };
                const count = try cubicPieces(cubic);
                for (0..count) |index| try outline.addCurve(cubicPiece(cubic, index, count));
                at = by[2];
            },
            .arc => |arc| {
                const count = try arcPieces(arc);
                for (0..count) |index| try outline.addCurve(arcPiece(arc, index, count));
                at = arc.to;
            },
            // A move always follows, so where the pen is doesn't matter.
            .close => try outline.add(.close),
        };
        assert(outline.steps_count >= segments.len);
    }
};

fn rounded(point: Point) error{OutOfRange}!Rounded {
    var result: Rounded = undefined;
    for (&result, point) |*to, from| {
        // Many points are halfway between two hundredths, but for an error in their last bits,
        // which depends on the computer and how this was built. Rounding that away first gives
        // the same bytes everywhere.
        const hundredths = @round(@round(from * 1e8) / 1e6);
        // Also refuses what isn't a number.
        if (!(@abs(hundredths) <= std.math.maxInt(i16))) return error.OutOfRange;
        to.* = @intFromFloat(hundredths);
        assert(@abs(@as(f64, @floatFromInt(to.*)) / 100 - from) <= 0.005 + 1e-7);
    }
    return result;
}

pub const Cubic = [4]Point;

/// One quadratic strays at most sqrt(3)/36 * |p3 - 3 p2 + 3 p1 - p0|, and n of them n^3 times less.
pub fn cubicPieces(cubic: Cubic) error{TooManyPieces}!usize {
    var thirds: Point = undefined;
    for (&thirds, 0..) |*third, axis| {
        third.* = cubic[3][axis] - cubic[0][axis] + 3 * (cubic[1][axis] - cubic[2][axis]);
    }
    const strays = @sqrt(3.0) / 36.0 * std.math.hypot(thirds[0], thirds[1]);
    const count = @max(@ceil(std.math.cbrt(strays / split_strays_max)), 1);
    if (count > pieces_max) return error.TooManyPieces;
    assert(count >= 1); // Which nan isn't.
    return @intFromFloat(count);
}

fn cubicPiece(cubic: Cubic, index: usize, count: usize) [2]Point {
    assert(index < count);
    const t = part(index, count);
    const end = part(index + 1, count);
    assert(end > t);
    assert(end <= 1);
    const from = cubicAt(cubic, t);
    const to = cubicAt(cubic, end);
    var control: Point = undefined;
    // The closest quadratic: its control point is where its two cubic ones, stretched, average.
    for (&control, 0..) |*value, axis| {
        const slopes = cubicSlope(cubic, axis, t) - cubicSlope(cubic, axis, end);
        value.* = (from[axis] + to[axis]) / 2 + slopes * (end - t) / 4;
    }
    return .{ control, to };
}

fn part(index: usize, count: usize) f64 {
    return @as(f64, @floatFromInt(index)) / @as(f64, @floatFromInt(count));
}

pub fn cubicAt(cubic: Cubic, t: f64) Point {
    assert(t >= 0);
    assert(t <= 1);
    const s = 1 - t;
    var point: Point = undefined;
    for (&point, 0..) |*value, axis| {
        value.* = s * s * s * cubic[0][axis] + 3 * s * s * t * cubic[1][axis] +
            3 * s * t * t * cubic[2][axis] + t * t * t * cubic[3][axis];
    }
    return point;
}

fn cubicSlope(cubic: Cubic, axis: usize, t: f64) f64 {
    assert(axis < 2);
    assert(t >= 0);
    assert(t <= 1);
    const s = 1 - t;
    return 3 * (s * s * (cubic[1][axis] - cubic[0][axis]) +
        2 * s * t * (cubic[2][axis] - cubic[1][axis]) +
        t * t * (cubic[3][axis] - cubic[2][axis]));
}

/// A quadratic along the tangents of a circle strays most in its middle, by (1 - c)^2 / 2c of the
/// radius, where c is the cosine of half its angle. An ellipse is a circle that is stretched by its
/// longer radius at most.
pub fn arcPieces(arc: svg.Arc) error{TooManyPieces}!usize {
    const radius = @max(arc.radii[0], arc.radii[1]);
    // No piece turns more than a quarter. An error in rounding past one doesn't need another.
    const quarters = @ceil(@abs(arc.sweep) / (std.math.pi / 2.0) - 1e-9);
    if (!(quarters <= 4)) return error.TooManyPieces;
    const first: usize = @intFromFloat(@max(quarters, 1));
    assert(first >= 1);
    assert(first <= 4);
    for (first..pieces_max + 1) |count| {
        const c = @cos(arc.sweep / 2 * part(1, count));
        if (radius * (1 - c) * (1 - c) / (2 * c) <= split_strays_max) return count;
    }
    return error.TooManyPieces;
}

fn arcPiece(arc: svg.Arc, index: usize, count: usize) [2]Point {
    assert(index < count);
    const half = arc.sweep / 2 * part(1, count);
    assert(@abs(half) <= std.math.pi / 4.0 + 1e-6); // An eighth, so that `reach` is small.
    const middle = arc.start + arc.sweep * part(index, count) + half;
    const reach = 1 / @cos(half);
    const end = middle + half;
    return .{
        arc.place(.{ reach * @cos(middle), reach * @sin(middle) }),
        if (index + 1 == count) arc.to else arc.place(.{ @cos(end), @sin(end) }),
    };
}
