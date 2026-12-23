//! Finds icons by name, tag and category as a program runs. A program that calls none of this has
//! none of it in its binary.

const std = @import("std");
const Icon = @import("icon.zig").Icon;
const Packed = @import("unpack.zig").Packed;
const generated = @import("icons/names.zig");
const offsets = @import("icons/offsets.zig");
const assert = std.debug.assert;

/// Phosphor's own. `@tagName` gives one as Phosphor writes it, such as "maps & travel".
pub const Category = generated.Category;

/// Every icon's name, sorted, as Phosphor writes it: "arrow-left".
pub const names: []const []const u8 = &generated.names;

pub const Info = struct {
    name: []const u8,
    /// An older name, which `find` and `info` take too.
    alias: ?[]const u8,
    categories: []const Category,
    /// Phosphor's own, unchanged. Those with asterisks, such as "*new*", mark a release.
    tags: []const []const u8,
};

pub const Weight = enum { thin, light, regular, bold, fill, duotone };

/// The icon with a name such as "arrow-left". This puts every icon of the weight in the binary.
pub fn find(comptime weight: Weight, name: []const u8) ?Icon {
    const icons = comptime switch (weight) {
        .thin => Packed(@embedFile("icons/thin.bin")).all(&offsets.thin),
        .light => Packed(@embedFile("icons/light.bin")).all(&offsets.light),
        .regular => Packed(@embedFile("icons/regular.bin")).all(&offsets.regular),
        .bold => Packed(@embedFile("icons/bold.bin")).all(&offsets.bold),
        .fill => Packed(@embedFile("icons/fill.bin")).all(&offsets.fill),
        .duotone => Packed(@embedFile("icons/duotone.bin")).all(&offsets.duotone),
    };
    comptime assert(icons.len == names.len);
    const index = indexOf(name) orelse return null;
    assert(index < icons.len);
    return icons[index];
}

/// An icon's alias, categories and tags.
pub fn info(name: []const u8) ?*const Info {
    comptime assert(generated.infos.len == names.len);
    return &generated.infos[indexOf(name) orelse return null];
}

fn indexOf(name: []const u8) ?usize {
    const found = std.sort.binarySearch([]const u8, names, name, struct {
        fn compare(wanted: []const u8, each: []const u8) std.math.Order {
            return std.mem.order(u8, wanted, each);
        }
    }.compare);
    if (found) |index| {
        assert(std.mem.eql(u8, names[index], name));
        return index;
    }
    for (generated.aliases) |alias| {
        assert(alias.index < names.len);
        if (std.mem.eql(u8, alias.name, name)) return alias.index;
    }
    return null;
}

/// The names of the icons whose name, alias, tags or categories contain the query, as many as fit
/// in the buffer. An icon with that very name comes first, then others by name, then the rest.
/// Letters match in either case, and a space matches a hyphen. An empty query matches every icon.
pub fn search(query: []const u8, buffer: [][]const u8) []const []const u8 {
    var count: usize = 0;
    for ([_]Match{ .whole_name, .name, .other }) |wanted| {
        for (&generated.infos) |*each| {
            if (match(each, query) != wanted) continue;
            assert(count <= buffer.len);
            if (count == buffer.len) return buffer;
            buffer[count] = each.name;
            count += 1;
        }
    }
    assert(count <= names.len); // As each icon matches in one way.
    return buffer[0..count];
}

/// From the best.
const Match = enum { whole_name, name, other };

fn match(each: *const Info, query: []const u8) ?Match {
    assert(each.name.len > 0);
    for ([_]?[]const u8{ each.name, each.alias }) |maybe| {
        const name = maybe orelse continue;
        if (name.len == query.len and contains(name, query)) return .whole_name;
    }
    if (contains(each.name, query)) return .name;
    if (each.alias) |alias| if (contains(alias, query)) return .name;
    for (each.tags) |tag| {
        // So that "new" finds newspapers, and not every icon marked "*new*".
        assert(tag.len > 0);
        const is_mark = tag[0] == '*';
        if (is_mark and tag.len != query.len) continue;
        if (contains(tag, query)) return .other;
    }
    for (each.categories) |category| if (contains(@tagName(category), query)) return .other;
    return null;
}

fn contains(text: []const u8, query: []const u8) bool {
    if (query.len > text.len) return false;
    for (0..text.len - query.len + 1) |start| {
        assert(start + query.len <= text.len);
        for (text[start..][0..query.len], query) |a, b| {
            if (folded(a) != folded(b)) break;
        } else return true;
    }
    return false;
}

fn folded(byte: u8) u8 {
    return if (byte == ' ' or byte == '_') '-' else std.ascii.toLower(byte);
}

test "names and aliases have their info" {
    try std.testing.expectEqualStrings("arrow-left", info("arrow-left").?.name);
    try std.testing.expectEqual(info("asclepius").?, info("caduceus").?);
    try std.testing.expectEqualStrings("caduceus", info("asclepius").?.alias.?);
    try std.testing.expectEqual(null, info("arrow_left"));
    try std.testing.expectEqual(null, info(""));
    const acorn = info("acorn").?;
    try std.testing.expectEqualSlices(Category, &.{ .finances, .nature }, acorn.categories);
    try std.testing.expectEqualStrings("savings", acorn.tags[1]);
    for (names, 0..) |name, index| {
        try std.testing.expectEqual(index, indexOf(name));
        try std.testing.expectEqualStrings(name, generated.infos[index].name);
        if (index > 0) try std.testing.expect(std.mem.lessThan(u8, names[index - 1], name));
        for (generated.infos[index].tags) |tag| try std.testing.expect(tag.len > 0);
    }
}

test "search" {
    const buffer = try std.testing.allocator.alloc([]const u8, names.len);
    defer std.testing.allocator.free(buffer);
    // The very name first, then others in order.
    const hearts = search("Heart", buffer);
    try std.testing.expectEqualStrings("heart", hearts[0]);
    try std.testing.expectEqualStrings("calendar-heart", hearts[1]);
    try std.testing.expectEqualStrings("hand-heart", hearts[2]);
    try std.testing.expectEqualStrings("arrow-left", search("arrow left", buffer)[0]);
    try std.testing.expectEqualStrings("asclepius", search("caduceus", buffer)[0]);
    // By tag, and by category.
    try expectFound("acorn", search("veggies", buffer));
    try expectFound("acorn", search("finances", buffer));
    // "*new*" only in full.
    try expectFound("acorn", search("*new*", buffer));
    for (search("new", buffer)) |name| try std.testing.expect(!std.mem.eql(u8, name, "acorn"));
    // At either end, and longer than a name.
    try expectFound("heart-break", search("K", buffer));
    try expectFound("acorn", search("acor", buffer));
    try std.testing.expectEqualStrings("arrow-left", search("arrow_left", buffer)[0]);
    try std.testing.expectEqual(1, search("smiley-x-eyes", buffer).len);
    try std.testing.expectEqual(0, search("no such icon", buffer).len);
    try std.testing.expectEqual(names.len, search("", buffer).len);
    try std.testing.expectEqual(3, search("", buffer[0..3]).len);
    try std.testing.expectEqual(0, search("", buffer[0..0]).len);
}

fn expectFound(name: []const u8, found: []const []const u8) !void {
    for (found) |each| if (std.mem.eql(u8, each, name)) return;
    return error.NotFound;
}
