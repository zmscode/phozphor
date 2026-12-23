//! Makes the files of `src/icons` from Phosphor's npm package.

const std = @import("std");
const assert = std.debug.assert;
pub const archive = @import("archive.zig");
pub const curves = @import("curves.zig");
pub const metadata = @import("metadata.zig");
pub const svg = @import("svg.zig");
const names = @import("names.zig");

pub const weights = [_][]const u8{ "thin", "light", "regular", "bold", "fill", "duotone" };
/// In each weight. Another number means that the package isn't the one this was written for.
pub const icons_count = 1512;

pub const Output = struct { name: []const u8, contents: []const u8 };

/// Comes first in each file of Zig.
pub const header = "//! Written by `zig build generate` from @phosphor-icons/core " ++
    archive.version ++ ". Don't edit it.\n" ++
    "//! Phosphor's licence is in LICENSE, beside this file.\n\n";

/// Large enough that it isn't for the stack.
const Work = struct {
    segments: svg.Outline = .{},
    steps: curves.Outline = .{},
};

/// Where each icon of a weight starts in its bytes, and where the last ends.
pub const Offsets = [icons_count + 1]u32;

pub const Error = error{
    BadName,
    FileNotFound,
    NamedTwice,
    UnknownCategory,
    UnknownFile,
    WriteFailed,
    WrongCount,
} || svg.Error || curves.Error || metadata.Error;

/// The same package gives the same bytes: names are sorted, and nothing else comes in.
pub fn createOutputs(arena: std.mem.Allocator, files: archive.Files) Error![]const Output {
    var outputs: std.ArrayList(Output) = .empty;
    const icons = try createIcons(arena, files);
    try expectNoOthers(files, icons);
    const offsets = try arena.alloc(Offsets, weights.len);
    for (weights, offsets) |weight, *starts| {
        const bytes = try createBytes(arena, files, icons, weight, starts);
        try outputs.append(arena, .{
            .name = try std.fmt.allocPrint(arena, "{s}.bin", .{weight}),
            .contents = bytes,
        });
        try outputs.append(arena, .{
            .name = try std.fmt.allocPrint(arena, "{s}.zig", .{weight}),
            .contents = try names.createWeight(arena, weight, icons, starts),
        });
    }
    const path = "package/dist/types.d.ts";
    const types = files.get(path) orelse return archive.fail(path, error.FileNotFound);
    const categories = metadata.createCategories(arena, types) catch |err|
        return archive.fail(path, err);
    try outputs.append(arena, .{
        .name = "names.zig",
        .contents = try names.createNames(arena, categories, icons),
    });
    try outputs.append(arena, .{
        .name = "offsets.zig",
        .contents = try names.createOffsets(arena, offsets),
    });
    const licence = files.get("package/LICENSE") orelse return error.FileNotFound;
    try outputs.append(arena, .{ .name = "LICENSE", .contents = licence });
    assert(icons.len == icons_count);
    assert(outputs.items.len == 2 * weights.len + 3);
    return outputs.items;
}

/// Every icon, sorted by name, each name being one that Zig can take with underscores.
fn createIcons(arena: std.mem.Allocator, files: archive.Files) Error![]const metadata.Icon {
    const path = "package/dist/icons.d.ts";
    const declarations = files.get(path) orelse return archive.fail(path, error.FileNotFound);
    const unsorted = metadata.createIcons(arena, declarations) catch |err|
        return archive.fail(path, err);
    if (unsorted.len != icons_count) return archive.fail(path, error.WrongCount);
    const icons = try arena.dupe(metadata.Icon, unsorted);
    std.mem.sort(metadata.Icon, icons, {}, struct {
        fn isBefore(_: void, a: metadata.Icon, b: metadata.Icon) bool {
            return std.mem.lessThan(u8, a.name, b.name);
        }
    }.isBefore);
    var seen: std.StringHashMapUnmanaged(void) = .empty;
    for (icons) |icon| {
        for ([_]?[]const u8{ icon.name, icon.alias }) |maybe| {
            const name = maybe orelse continue;
            if (!isName(name)) return archive.fail(name, error.BadName);
            const entry = try seen.getOrPut(arena, name);
            if (entry.found_existing) return archive.fail(name, error.NamedTwice);
        }
    }
    assert(icons.len == icons_count);
    assert(seen.count() >= icons_count);
    return icons;
}

/// Whether Zig can take it, with underscores.
fn isName(name: []const u8) bool {
    for (name) |byte| switch (byte) {
        'a'...'z', '0'...'9', '-' => {},
        else => return false,
    };
    return name.len > 0;
}

/// Every file has an icon. `createBytes` finds that every icon has its files.
fn expectNoOthers(files: archive.Files, icons: []const metadata.Icon) Error!void {
    assert(icons.len == icons_count);
    var count: usize = 0;
    for (files.keys()) |path| {
        const name = std.mem.cutPrefix(u8, path, "package/assets/") orelse continue;
        count += 1;
        const icon = iconOf(name) orelse return archive.fail(path, error.UnknownFile);
        const index = std.sort.binarySearch(metadata.Icon, icons, icon, struct {
            fn compare(wanted: []const u8, each: metadata.Icon) std.math.Order {
                return std.mem.order(u8, wanted, each.name);
            }
        }.compare);
        if (index == null) return archive.fail(path, error.UnknownFile);
    }
    assert(count <= files.count());
    if (count != weights.len * icons_count) return error.WrongCount;
}

/// `bold/arrow-left-bold.svg` as `arrow-left`.
fn iconOf(path: []const u8) ?[]const u8 {
    const weight, const file = std.mem.cutScalar(u8, path, '/') orelse return null;
    assert(weight.len + file.len + 1 == path.len);
    const whole = std.mem.cutSuffix(u8, file, ".svg") orelse return null;
    if (std.mem.eql(u8, weight, "regular")) return whole;
    const dashed = std.mem.cutSuffix(u8, whole, weight) orelse return null;
    assert(dashed.len <= whole.len);
    return std.mem.cutSuffix(u8, dashed, "-");
}

/// Where the package keeps an icon, such as `package/assets/bold/heart-bold.svg`.
pub fn createPath(
    arena: std.mem.Allocator,
    weight: []const u8,
    name: []const u8,
) error{OutOfMemory}![]const u8 {
    assert(weight.len > 0);
    assert(name.len > 0);
    if (std.mem.eql(u8, weight, "regular")) {
        return std.fmt.allocPrint(arena, "package/assets/regular/{s}.svg", .{name});
    }
    return std.fmt.allocPrint(arena, "package/assets/{s}/{s}-{s}.svg", .{ weight, name, weight });
}

/// Packs a weight's icons one after another, and says in `offsets` where each starts.
fn createBytes(
    arena: std.mem.Allocator,
    files: archive.Files,
    icons: []const metadata.Icon,
    weight: []const u8,
    offsets: *Offsets,
) Error![]const u8 {
    const work = try arena.create(Work);
    var bytes: std.Io.Writer.Allocating = .init(arena);
    offsets[0] = 0;
    for (icons, offsets[1..]) |icon, *end| {
        const path = try createPath(arena, weight, icon.name);
        const source = files.get(path) orelse return archive.fail(path, error.FileNotFound);
        pack(work, &bytes.writer, source) catch |err| return archive.fail(path, err);
        end.* = @intCast(bytes.written().len);
    }
    assert(offsets[0] < offsets[1]);
    assert(offsets[icons_count] == bytes.written().len);
    return bytes.written();
}

/// Writes an icon as `src/unpack.zig` reads it: how many layers, then for each its opacity in
/// hundredths, how many steps, and the steps. A step is its kind and its points, in hundredths.
/// Numbers are little-endian.
fn pack(work: *Work, writer: *std.Io.Writer, source: []const u8) Error!void {
    const document = try svg.readDocument(source);
    assert(document.paths_count > 0);
    try writer.writeByte(@intCast(document.paths_count));
    for (document.paths()) |path| {
        try work.segments.read(path.d);
        try work.steps.convert(work.segments.segments());
        const steps = work.steps.steps();
        assert(path.opacity <= 100);
        try writer.writeByte(path.opacity);
        try writer.writeInt(u16, @intCast(steps.len), .little);
        for (steps) |step| switch (step) {
            .move => |to| try packStep(writer, 0, &.{to}),
            .line => |to| try packStep(writer, 1, &.{to}),
            .curve => |by| try packStep(writer, 2, &by),
            .close => try packStep(writer, 3, &.{}),
        };
    }
}

comptime {
    assert(svg.paths_max <= std.math.maxInt(u8));
    assert(curves.steps_max <= std.math.maxInt(u16));
}

fn packStep(
    writer: *std.Io.Writer,
    kind: u8,
    points: []const curves.Rounded,
) error{WriteFailed}!void {
    assert(kind <= 3);
    assert(points.len <= 2);
    try writer.writeByte(kind);
    for (points) |point| {
        try writer.writeInt(i16, point[0], .little);
        try writer.writeInt(i16, point[1], .little);
    }
}
