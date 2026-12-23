//! Writes the files of Zig in `src/icons`, laid out as `zig fmt` would.

const std = @import("std");
const generate = @import("generate.zig");
const metadata = @import("metadata.zig");
const assert = std.debug.assert;

const Writer = std.Io.Writer;

/// A weight's icons, each a declaration of its own, so that a program has only those it names.
pub fn createWeight(
    arena: std.mem.Allocator,
    weight: []const u8,
    icons: []const metadata.Icon,
    offsets: *const generate.Offsets,
) error{ OutOfMemory, WriteFailed }![]const u8 {
    assert(icons.len + 1 == offsets.len);
    var out: Writer.Allocating = .init(arena);
    try out.writer.print(generate.header ++
        \\const Packed = @import("../unpack.zig").Packed(@embedFile("{s}.bin"));
        \\
        \\
    , .{weight});
    for (icons, offsets[0..icons.len], offsets[1..]) |icon, start, end| {
        assert(start < end);
        const identifier = try arena.dupe(u8, icon.name);
        std.mem.replaceScalar(u8, identifier, '-', '_');
        try out.writer.print("pub const {f} = Packed.icon({d}, {d});\n", .{
            std.zig.fmtId(identifier), start, end - start,
        });
    }
    return out.written();
}

pub fn createOffsets(
    arena: std.mem.Allocator,
    offsets: []const generate.Offsets,
) error{ OutOfMemory, WriteFailed }![]const u8 {
    assert(offsets.len == generate.weights.len);
    var out: Writer.Allocating = .init(arena);
    try out.writer.writeAll(generate.header ++
        "// Where each icon starts in its weight's bytes, in the order of `names`, and where\n" ++
        "// the last ends.\n");
    for (generate.weights, offsets) |weight, *starts| {
        assert(starts[0] == 0);
        try out.writer.print("\npub const {s} = [_]u32{{\n", .{weight});
        for (starts) |start| try out.writer.print("    {d},\n", .{start});
        try out.writer.writeAll("};\n");
    }
    return out.written();
}

pub fn createNames(
    arena: std.mem.Allocator,
    categories: []const metadata.Category,
    icons: []const metadata.Icon,
) error{ OutOfMemory, UnknownCategory, WriteFailed }![]const u8 {
    assert(categories.len > 0);
    assert(icons.len > 0);
    var out: Writer.Allocating = .init(arena);
    const writer = &out.writer;
    try writer.writeAll(generate.header ++
        \\const Info = @import("../catalogue.zig").Info;
        \\
        \\/// Phosphor's own, named as it writes them.
        \\pub const Category = enum {
        \\
    );
    for (categories) |category| {
        try writer.print("    {f},\n", .{std.zig.fmtId(category.label)});
    }
    try writer.writeAll("};\n\n/// Sorted.\npub const names = [_][]const u8{\n");
    for (icons) |icon| try writer.print("    \"{s}\",\n", .{icon.name});
    try writer.writeAll(
        \\};
        \\
        \\/// An older name, and where the icon's own is in `names`.
        \\pub const Alias = struct { name: []const u8, index: u16 };
        \\
        \\pub const aliases = [_]Alias{
        \\
    );
    for (icons, 0..) |icon, index| {
        const alias = icon.alias orelse continue;
        try writer.print("    .{{ .name = \"{s}\", .index = {d} }},\n", .{ alias, index });
    }
    try writer.writeAll("};\n\n/// In the order of `names`.\npub const infos = [_]Info{\n");
    for (icons) |icon| try writeInfo(writer, categories, icon);
    try writer.writeAll("};\n");
    return out.written();
}

fn writeInfo(
    writer: *Writer,
    categories: []const metadata.Category,
    icon: metadata.Icon,
) error{ UnknownCategory, WriteFailed }!void {
    assert(categories.len > 0);
    assert(icon.name.len > 0);
    try writer.print("    .{{\n        .name = \"{s}\",\n", .{icon.name});
    if (icon.alias) |alias| {
        try writer.print("        .alias = \"{s}\",\n", .{alias});
    } else try writer.writeAll("        .alias = null,\n");
    try writer.writeAll("        .categories = &.{");
    for (icon.categories) |key| {
        const label = for (categories) |category| {
            if (std.mem.eql(u8, category.key, key)) break category.label;
        } else return error.UnknownCategory;
        try writer.print("\n            .{f},", .{std.zig.fmtId(label)});
    }
    try writeEnd(writer, icon.categories.len);
    try writer.writeAll("        .tags = &.{");
    for (icon.tags) |tag| try writer.print("\n            \"{f}\",", .{std.zig.fmtString(tag)});
    try writeEnd(writer, icon.tags.len);
    try writer.writeAll("    },\n");
}

/// Of a list, which is on one line if nothing is in it.
fn writeEnd(writer: *Writer, count: usize) error{WriteFailed}!void {
    try writer.writeAll(if (count == 0) "},\n" else "\n        },\n");
}
