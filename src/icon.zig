const std = @import("std");
const assert = std.debug.assert;

/// Across, then down.
pub const Point = [2]f32;

pub const Step = union(enum) {
    move: Point,
    line: Point,
    /// A quadratic curve: its control point, then its end.
    curve: [2]Point,
    close,
};

/// Contours to fill by the non-zero rule. Each is a move, its lines and curves, and a close.
pub const Layer = struct {
    /// Above 0, and 1 at most.
    opacity: f32,
    steps: []const Step,

    /// Calls the sink's `moveTo(point)`, `lineTo(point)`, `curveTo(control, end)` and `close()`,
    /// where points are `[2]f32` in units of the icon. The sink scales and places them. Each of its
    /// functions returns nothing, or an error, and this stops at the first error.
    pub fn draw(layer: Layer, sink: anytype) Result(@TypeOf(sink)) {
        assert(layer.steps.len > 0);
        assert(layer.steps[0] == .move);
        for (layer.steps) |step| switch (step) {
            .move => |to| {
                const result = sink.moveTo(to);
                if (@TypeOf(result) != void) try result;
            },
            .line => |to| {
                const result = sink.lineTo(to);
                if (@TypeOf(result) != void) try result;
            },
            .curve => |by| {
                assert(std.math.isFinite(by[1][0]));
                assert(std.math.isFinite(by[1][1]));
                const result = sink.curveTo(by[0], by[1]);
                if (@TypeOf(result) != void) try result;
            },
            .close => {
                const result = sink.close();
                if (@TypeOf(result) != void) try result;
            },
        };
    }
};

pub const Icon = struct {
    /// Of the square that it is drawn in, from 0 on both axes.
    side: f32 = 256,
    /// From the back to the front.
    layers: []const Layer,

    /// Draws every layer, without its opacity. For duotone, draw each layer on its own instead.
    pub fn draw(icon: Icon, sink: anytype) Result(@TypeOf(sink)) {
        assert(icon.side > 0);
        assert(icon.layers.len > 0);
        for (icon.layers) |layer| {
            const result = layer.draw(sink);
            if (@TypeOf(result) != void) try result;
        }
    }
};

/// `void`, or an error union if one of the sink's functions gives one.
fn Result(comptime Sink: type) type {
    const sink: Sink = undefined;
    const point: Point = undefined;
    return @TypeOf(
        sink.moveTo(point),
        sink.lineTo(point),
        sink.curveTo(point, point),
        sink.close(),
    );
}

const Counter = struct {
    calls: [4]u32 = @splat(0),
    last: Point = .{ 0, 0 },

    pub fn moveTo(counter: *Counter, to: Point) void {
        counter.calls[0] += 1;
        counter.last = to;
    }
    pub fn lineTo(counter: *Counter, to: Point) void {
        counter.calls[1] += 1;
        counter.last = to;
    }
    pub fn curveTo(counter: *Counter, control: Point, end: Point) void {
        counter.calls[2] += 1;
        counter.last = .{ control[0], end[1] };
    }
    pub fn close(counter: *Counter) void {
        counter.calls[3] += 1;
    }
};

const sample: Icon = .{ .layers = &.{
    .{ .opacity = 0.2, .steps = &.{ .{ .move = .{ 1, 2 } }, .{ .line = .{ 3, 4 } }, .close } },
    .{ .opacity = 1, .steps = &.{
        .{ .move = .{ 5, 6 } }, .{ .curve = .{ .{ 7, 8 }, .{ 9, 10 } } }, .close,
    } },
} };

test "a sink gets every step, in order" {
    var counter: Counter = .{};
    comptime assert(@TypeOf(sample.draw(&counter)) == void);
    sample.layers[0].draw(&counter);
    try std.testing.expectEqual([4]u32{ 1, 1, 0, 1 }, counter.calls);
    try std.testing.expectEqual(Point{ 3, 4 }, counter.last);
    counter = .{};
    sample.draw(&counter);
    try std.testing.expectEqual([4]u32{ 2, 1, 1, 2 }, counter.calls);
    // The control point comes first.
    try std.testing.expectEqual(Point{ 7, 10 }, counter.last);
}

const Full = struct {
    room: u32,

    fn take(full: *Full) error{Full}!void {
        if (full.room == 0) return error.Full;
        full.room -= 1;
    }
    pub fn moveTo(full: *Full, _: Point) error{Full}!void {
        try full.take();
    }
    pub fn lineTo(full: *Full, _: Point) error{Full}!void {
        try full.take();
    }
    pub fn curveTo(full: *Full, _: Point, _: Point) error{Full}!void {
        try full.take();
    }
    pub fn close(full: *Full) error{Full}!void {
        try full.take();
    }
};

// Fails at each step in turn, so in each of the sink's functions, and then at none.
test "a sink's error comes back from every step" {
    for (0..6) |room| {
        var full: Full = .{ .room = @intCast(room) };
        try std.testing.expectError(error.Full, sample.draw(&full));
        try std.testing.expectEqual(0, full.room);
    }
    var enough: Full = .{ .room = 6 };
    try sample.draw(&enough);
}

const OneFails = struct {
    closed: u32 = 0,

    pub fn moveTo(_: *OneFails, _: Point) void {}
    pub fn lineTo(_: *OneFails, _: Point) void {}
    pub fn curveTo(_: *OneFails, _: Point, _: Point) void {}
    pub fn close(one: *OneFails) error{Full}!void {
        one.closed += 1;
        if (one.closed == 2) return error.Full;
    }
};

test "a sink where only one function can fail" {
    var one: OneFails = .{};
    try sample.layers[0].draw(&one);
    try std.testing.expectError(error.Full, sample.layers[1].draw(&one));
}
