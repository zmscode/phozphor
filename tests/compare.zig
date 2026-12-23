//! Compares icons with how macOS draws their SVGs. Both are drawn eight times larger, and each 8 by
//! 8 pixels averaged, for close to exact coverage.

const std = @import("std");
const generator = @import("generator");
const phozphor = @import("phozphor");
const Canvas = @import("canvas").Canvas;
const assert = std.debug.assert;

const oversampling = 8;
pub const sizes = [_]usize{ 16, 24, 48 };
const side_max = sizes[sizes.len - 1] * oversampling;
/// How far a pixel's coverage may be from macOS's. Curves may stray 0.1 of the 256, along both
/// edges of a stroke, and matter most at the largest size.
pub const apart_max = 2.0 * 0.1 * 48.0 / 256.0;

extern fn phozphor_draw_svg(
    source: [*]const u8,
    source_size: usize,
    rgba: [*]u8,
    side: usize,
) bool;

pub const Error = error{
    BlankImage,
    FileNotFound,
    IconNotFound,
    NoImage,
    OutOfMemory,
    TooManyCrossings,
    TooManyLines,
};

/// Large, so it isn't for the stack.
pub const Work = struct {
    canvas: Canvas,
    ink: [side_max * side_max]f32,
    rgba: [side_max * side_max * 4]u8,

    /// The most that a pixel's coverage differs by, from 0 to 1.
    pub fn compare(
        work: *Work,
        source: []const u8,
        icon: phozphor.Icon,
        size: usize,
    ) error{ BlankImage, NoImage, TooManyCrossings, TooManyLines }!f32 {
        const side = size * oversampling;
        assert(side <= side_max);
        assert(source.len > 0);
        const rgba = work.rgba[0 .. side * side * 4];
        if (!phozphor_draw_svg(source.ptr, source.len, rgba.ptr, side)) return error.NoImage;
        work.canvas = .init(side, side, work.ink[0 .. side * side]);
        work.canvas.scale = @as(f32, @floatFromInt(side)) / icon.side;
        for (icon.layers) |layer| {
            try layer.draw(&work.canvas);
            try work.canvas.fill(layer.opacity);
        }
        var worst: f32 = 0;
        var total: f32 = 0;
        for (0..size) |y| for (0..size) |x| {
            const ours, const theirs = work.average(side, x * oversampling, y * oversampling);
            worst = @max(worst, @abs(ours - theirs));
            total += theirs;
        };
        // Two blank images would be the same.
        if (total == 0) return error.BlankImage;
        return worst;
    }

    fn average(work: *const Work, side: usize, left: usize, top: usize) [2]f32 {
        assert(left + oversampling <= side);
        assert(top + oversampling <= side);
        var ours: f32 = 0;
        var theirs: f32 = 0;
        for (top..top + oversampling) |y| for (left..left + oversampling) |x| {
            ours += work.ink[y * side + x];
            theirs += @as(f32, @floatFromInt(work.rgba[(y * side + x) * 4 + 3])) / 255;
        };
        const count = oversampling * oversampling;
        return .{ ours / count, theirs / count };
    }
};

/// Prints the icons that are too far from macOS's, and gives the furthest.
pub fn createReport(
    gpa: std.mem.Allocator,
    files: generator.archive.Files,
    comptime weight: phozphor.Weight,
    names: []const []const u8,
) Error!f32 {
    assert(names.len > 0);
    const work = try gpa.create(Work);
    defer gpa.destroy(work);
    var worst: f32 = 0;
    for (names) |name| {
        const path = try generator.createPath(gpa, @tagName(weight), name);
        defer gpa.free(path);
        const file = files.get(path) orelse return error.FileNotFound;
        // macOS doesn't know currentColor here.
        const source = try std.mem.replaceOwned(u8, gpa, file, "currentColor", "#000000");
        defer gpa.free(source);
        const icon = phozphor.find(weight, name) orelse return error.IconNotFound;
        for (sizes) |size| {
            const apart = try work.compare(source, icon, size);
            worst = @max(worst, apart);
            if (apart <= apart_max) continue;
            std.debug.print("{s} at {d}: {d:.4}\n", .{ path, size, apart });
        }
    }
    assert(worst <= 1);
    return worst;
}
