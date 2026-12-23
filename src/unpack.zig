//! Reads the packed icons as a program is compiled. `tools/generate` writes them, and says how.

const std = @import("std");
const assert = std.debug.assert;
const icons = @import("icon.zig");

pub fn Packed(comptime bytes: []const u8) type {
    return struct {
        /// Copies out the icon's own bytes first: reading them one at a time from the whole file
        /// made compiling some 80 times slower.
        pub fn icon(comptime start: usize, comptime length: usize) icons.Icon {
            comptime assert(start + length <= bytes.len);
            return comptime unpack(length, bytes[start..][0..length].*);
        }

        /// Every icon, from where each starts, and where the last ends.
        pub fn all(comptime offsets: []const u32) [offsets.len - 1]icons.Icon {
            comptime {
                @setEvalBranchQuota(1000 + 20 * bytes.len);
                assert(offsets[offsets.len - 1] == bytes.len);
                var result: [offsets.len - 1]icons.Icon = undefined;
                for (&result, offsets[0 .. offsets.len - 1], offsets[1..]) |*each, start, end| {
                    each.* = icon(start, end - start);
                }
                return result;
            }
        }
    };
}

fn unpack(comptime length: usize, comptime bytes: [length]u8) icons.Icon {
    @setEvalBranchQuota(1000 + 20 * length);
    assert(length > 0);
    var at = 1;
    assert(bytes[0] > 0);
    var layers: [bytes[0]]icons.Layer = undefined;
    for (&layers) |*layer| {
        const opacity = @as(f32, bytes[at]) / 100;
        var steps: [@as(u16, bytes[at + 1]) | @as(u16, bytes[at + 2]) << 8]icons.Step = undefined;
        at += 3;
        for (&steps) |*step| {
            const kind = bytes[at];
            at += 1;
            switch (kind) {
                0 => step.* = .{ .move = point(length, bytes, at) },
                1 => step.* = .{ .line = point(length, bytes, at) },
                2 => step.* = .{ .curve = .{
                    point(length, bytes, at), point(length, bytes, at + 4),
                } },
                3 => step.* = .close,
                else => unreachable, // `tools/generate` writes no others.
            }
            at += switch (kind) {
                0, 1 => 4,
                2 => 8,
                else => 0,
            };
        }
        assert(steps[0] == .move);
        const done = steps;
        layer.* = .{ .opacity = opacity, .steps = &done };
    }
    assert(at == length);
    const done = layers;
    return .{ .layers = &done };
}

/// Without a loop or assertions, as compiling a whole weight takes a third longer with them.
fn point(comptime length: usize, comptime bytes: [length]u8, comptime at: usize) icons.Point {
    const x: i16 = @bitCast(@as(u16, bytes[at]) | @as(u16, bytes[at + 1]) << 8);
    const y: i16 = @bitCast(@as(u16, bytes[at + 2]) | @as(u16, bytes[at + 3]) << 8);
    return .{ @as(f32, x) / 100, @as(f32, y) / 100 };
}

test "two layers, with every kind of step" {
    const packed_bytes = [_]u8{ 0xff, 0xff } ++ [_]u8{ 2, 20, 2, 0 } ++
        [_]u8{ 0, 100, 0, 0x9c, 0xff } ++ [_]u8{3} ++ [_]u8{ 100, 3, 0 } ++
        [_]u8{ 0, 0, 0, 0, 0 } ++ [_]u8{ 1, 0, 100, 50, 0 } ++
        [_]u8{ 2, 100, 0, 200, 0, 0x2c, 1, 0x90, 1 };
    const icon = Packed(&packed_bytes).icon(2, packed_bytes.len - 2);
    try std.testing.expectEqual(256, icon.side);
    try std.testing.expectEqual(2, icon.layers.len);
    try std.testing.expectEqual(0.2, icon.layers[0].opacity);
    try std.testing.expectEqualSlices(icons.Step, &.{
        .{ .move = .{ 1, -1 } }, .close,
    }, icon.layers[0].steps);
    try std.testing.expectEqual(1, icon.layers[1].opacity);
    try std.testing.expectEqualSlices(icons.Step, &.{
        .{ .move = .{ 0, 0 } },
        .{ .line = .{ 256, 0.5 } },
        .{ .curve = .{ .{ 1, 2 }, .{ 3, 4 } } },
    }, icon.layers[1].steps);
}
