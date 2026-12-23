//! Draws a few icons in every weight, and writes them as a PNG:
//!
//!     zig build run -- icons.png

const std = @import("std");
const assert = std.debug.assert;
const phozphor = @import("phozphor");
const Canvas = @import("canvas.zig").Canvas;

const size = 48;
const gap = 16;
const columns = 8;
const rows = 6;
const width = columns * (size + gap) + gap;
const height = rows * (size + gap) + gap;

/// The same icons in one weight. Only these are in the program.
fn row(comptime weight: type) [columns]phozphor.Icon {
    const line: [columns]phozphor.Icon = .{
        weight.heart, weight.arrow_left, weight.bell,        weight.gear,
        weight.house, weight.cloud_sun,  weight.paint_brush, weight.@"export",
    };
    for (line) |icon| assert(icon.side > 0);
    return line;
}

const icons = [rows][columns]phozphor.Icon{
    row(phozphor.thin), row(phozphor.light), row(phozphor.regular),
    row(phozphor.bold), row(phozphor.fill),  row(phozphor.duotone),
};

pub fn main(init: std.process.Init) !void {
    const arena = init.arena.allocator();
    const args = try init.minimal.args.toSlice(arena);
    if (args.len != 2) return error.WrongArguments;

    comptime assert(icons.len == rows);
    const canvas = try arena.create(Canvas);
    canvas.* = .init(width, height, try arena.alloc(f32, width * height));
    for (icons, 0..) |line, y| for (line, 0..) |icon, x| {
        canvas.origin = .{
            @floatFromInt(gap + x * (size + gap)),
            @floatFromInt(gap + y * (size + gap)),
        };
        canvas.scale = size / icon.side;
        // One layer at a time, as duotone's have an opacity each.
        for (icon.layers) |layer| {
            try layer.draw(canvas);
            try canvas.fill(layer.opacity);
        }
    };

    assert(canvas.lines_count == 0); // All was filled.
    const png = try createPng(arena, canvas);
    try std.Io.Dir.cwd().writeFile(init.io, .{ .sub_path = args[1], .data = png });
}

/// Black ink on white, in 8 bits of grey, without compression.
fn createPng(arena: std.mem.Allocator, canvas: *const Canvas) ![]const u8 {
    assert(canvas.width > 0);
    assert(canvas.height > 0);
    var png: std.Io.Writer.Allocating = .init(arena);
    const writer = &png.writer;
    try writer.writeAll("\x89PNG\r\n\x1a\n");
    var header: [13]u8 = undefined;
    std.mem.writeInt(u32, header[0..4], @intCast(canvas.width), .big);
    std.mem.writeInt(u32, header[4..8], @intCast(canvas.height), .big);
    header[8..].* = .{ 8, 0, 0, 0, 0 };
    try writeChunk(writer, "IHDR", &header);

    // Each line has the number of its filter first, which is none.
    const stride = canvas.width + 1;
    const lines = try arena.alloc(u8, stride * canvas.height);
    for (0..canvas.height) |y| {
        lines[y * stride] = 0;
        const pixels = canvas.pixels[y * canvas.width ..][0..canvas.width];
        for (lines[y * stride + 1 ..][0..canvas.width], pixels) |*byte, ink| {
            assert(ink >= 0);
            assert(ink <= 1);
            byte.* = @intFromFloat(@round((1 - ink) * 255));
        }
    }
    var data: std.Io.Writer.Allocating = .init(arena);
    try data.writer.writeAll(&.{ 0x78, 0x01 });
    var rest: []const u8 = lines;
    // Ends as each turn takes a block from `rest`.
    while (rest.len > 0) {
        const block = rest[0..@min(rest.len, std.math.maxInt(u16))];
        rest = rest[block.len..];
        try data.writer.writeByte(@intFromBool(rest.len == 0));
        try data.writer.writeInt(u16, @intCast(block.len), .little);
        try data.writer.writeInt(u16, ~@as(u16, @intCast(block.len)), .little);
        try data.writer.writeAll(block);
    }
    try data.writer.writeInt(u32, std.hash.Adler32.hash(lines), .big);
    try writeChunk(writer, "IDAT", data.written());
    try writeChunk(writer, "IEND", "");
    assert(png.written().len > lines.len);
    return png.written();
}

fn writeChunk(
    writer: *std.Io.Writer,
    kind: *const [4]u8,
    data: []const u8,
) error{WriteFailed}!void {
    assert(data.len <= std.math.maxInt(u32));
    var sum: std.hash.Crc32 = .init();
    sum.update(kind);
    sum.update(data);
    try writer.writeInt(u32, @intCast(data.len), .big);
    try writer.writeAll(kind);
    try writer.writeAll(data);
    try writer.writeInt(u32, sum.final(), .big);
}

// Checks the parts of a picture of two pixels, whose checksums a viewer would refuse if wrong.
test "a small picture" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const canvas = try arena.allocator().create(Canvas);
    var pixels: [2]f32 = undefined;
    canvas.* = .init(2, 1, &pixels);
    pixels = .{ 0, 1 };
    const png = try createPng(arena.allocator(), canvas);
    try std.testing.expectEqualStrings("\x89PNG\r\n\x1a\n", png[0..8]);
    // White, then black, after the filter's number.
    try std.testing.expect(std.mem.find(u8, png, &.{ 0, 255, 0 }) != null);
    try std.testing.expectEqualStrings("IEND\xae\x42\x60\x82", png[png.len - 8 ..]);
}

test {
    _ = @import("canvas.zig");
}
