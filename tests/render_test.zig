const std = @import("std");
const compare = @import("compare.zig");
const package = @import("package.zig");
const phozphor = @import("phozphor");

/// With curves of every kind, one to three paths in `fill`, one layer in `duotone`, and a contour
/// that is left open.
const sample = [_][]const u8{
    "acorn",        "arrow-left",        "at",
    "bell",         "bookmarks-simple",  "cell-signal-none",
    "crane-tower",  "gear",              "heart",
    "lasso",        "music-notes-minus", "paint-brush",
    "puzzle-piece", "speaker-simple-x",  "yin-yang",
};

// Compares a sample of each weight with macOS's renderer, at 16, 24 and 48 pixels.
test "icons look as macOS draws them" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const files = try package.createFiles(arena.allocator());
    inline for (comptime std.enums.values(phozphor.Weight)) |weight| {
        const worst = try compare.createReport(std.testing.allocator, files, weight, &sample);
        try std.testing.expect(worst <= compare.apart_max);
    }
}

// Checks that the comparison notices another icon, and one in the wrong weight.
test "another icon doesn't look the same" {
    const work = try std.testing.allocator.create(compare.Work);
    defer std.testing.allocator.destroy(work);
    const square = "<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"0 0 256 256\">" ++
        "<path d=\"M64 64h128v128h-128Z\"/></svg>";
    try std.testing.expect(try work.compare(square, phozphor.regular.heart, 24) > 0.5);
    const icon: phozphor.Icon = .{ .layers = &.{.{ .opacity = 1, .steps = &.{
        .{ .move = .{ 64, 64 } },
        .{ .line = .{ 192, 64 } },
        .{ .line = .{ 192, 192 } },
        .{ .line = .{ 64, 192 } },
        .close,
    } }} };
    try std.testing.expect(try work.compare(square, icon, 24) < 0.005);
    try std.testing.expectError(error.NoImage, work.compare("not an image", icon, 24));
}
