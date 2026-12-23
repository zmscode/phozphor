//! The same program with whichever icons it is given.

const std = @import("std");
const assert = std.debug.assert;
const phozphor = @import("phozphor");

pub fn run(icons: []const phozphor.Icon) void {
    // So that the compiler can't work it all out beforehand.
    std.mem.doNotOptimizeAway(icons.ptr);
    assert(icons.len <= 10);
    var sum: Sum = .{};
    for (icons) |icon| icon.draw(&sum);
    assert(std.math.isFinite(sum.total));
    std.debug.print("{d} icons: {d}\n", .{ icons.len, sum.total });
}

const Sum = struct {
    total: f32 = 0,

    pub fn moveTo(sum: *Sum, to: phozphor.Point) void {
        sum.total += to[0] + to[1];
    }
    pub fn lineTo(sum: *Sum, to: phozphor.Point) void {
        sum.total += to[0] - to[1];
    }
    pub fn curveTo(sum: *Sum, control: phozphor.Point, end: phozphor.Point) void {
        sum.total += control[0] + end[1];
    }
    pub fn close(sum: *Sum) void {
        sum.total += 1;
    }
};
