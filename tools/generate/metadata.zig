//! Reads names, aliases, categories and tags from the package's TypeScript declarations, which are
//! as regular as JSON. Anything unexpected in them is an error.

const std = @import("std");
const assert = std.debug.assert;

pub const Category = struct {
    /// As the declarations refer to it, such as `DEVELOPMENT`.
    key: []const u8,
    /// Such as "technology & development".
    label: []const u8,
};

pub const Icon = struct {
    name: []const u8,
    alias: ?[]const u8 = null,
    /// As in `Category.key`.
    categories: []const []const u8,
    tags: []const []const u8,
};

pub const Error = error{ BadDeclaration, OutOfMemory };

pub fn createCategories(arena: std.mem.Allocator, types: []const u8) Error![]const Category {
    var reader: Reader = try .after(types, "export declare enum IconCategory {");
    var categories: std.ArrayList(Category) = .empty;
    // Ends as each turn takes a word from `rest`, or fails.
    while (!reader.take("}")) {
        const key = try reader.word();
        try reader.expect("=");
        try categories.append(arena, .{ .key = key, .label = try reader.string() });
        if (!reader.take(",")) {
            try reader.expect("}");
            break;
        }
    }
    if (categories.items.len == 0) return error.BadDeclaration;
    assert(reader.rest.len < types.len);
    assert(categories.items[0].key.len > 0);
    return categories.items;
}

pub fn createIcons(arena: std.mem.Allocator, declarations: []const u8) Error![]const Icon {
    var reader: Reader = try .after(declarations, "export declare const icons: readonly [");
    var icons: std.ArrayList(Icon) = .empty;
    try icons.append(arena, try createIcon(arena, &reader));
    // Ends as each turn takes a comma from `rest`.
    while (reader.take(",")) try icons.append(arena, try createIcon(arena, &reader));
    try reader.expect("];");
    reader.skipSpace();
    if (reader.rest.len > 0) return error.BadDeclaration;
    assert(icons.items[0].name.len < declarations.len);
    assert(icons.items.len > 0);
    return icons.items;
}

const Field = enum {
    name,
    pascal_name,
    alias,
    categories,
    figma_category,
    tags,
    codepoint,
    published_in,
    updated_in,
};

fn createIcon(arena: std.mem.Allocator, reader: *Reader) Error!Icon {
    const length = reader.rest.len;
    var icon: Icon = undefined;
    icon.alias = null;
    var seen: std.EnumSet(Field) = .empty;
    try reader.expect("{");
    // Ends as each turn takes a field from `rest`, or fails.
    while (!reader.take("}")) {
        try reader.expect("readonly");
        const field = std.meta.stringToEnum(Field, try reader.word()) orelse
            return error.BadDeclaration;
        if (seen.contains(field)) return error.BadDeclaration;
        seen.insert(field);
        try reader.expect(":");
        switch (field) {
            .name => icon.name = try reader.string(),
            .pascal_name => _ = try reader.string(), // Zig has no use for it.
            .alias => icon.alias = try readAlias(reader),
            .categories => icon.categories = try reader.createList(arena, .category),
            .figma_category => {
                try reader.expect("FigmaCategory.");
                _ = try reader.word(); // `categories` says as much.
            },
            .tags => icon.tags = try reader.createList(arena, .string),
            .codepoint, .published_in, .updated_in => try reader.number(),
        }
        try reader.expect(";");
    }
    for ([_]Field{ .name, .categories, .tags }) |field| {
        if (!seen.contains(field)) return error.BadDeclaration;
    }
    assert(reader.rest.len < length);
    assert(icon.name.len < length);
    return icon;
}

fn readAlias(reader: *Reader) Error![]const u8 {
    const length = reader.rest.len;
    try reader.expect("{");
    try reader.expect("readonly");
    try reader.expect("name:");
    const alias = try reader.string();
    try reader.expect(";");
    try reader.expect("readonly");
    try reader.expect("pascal_name:");
    _ = try reader.string(); // Zig has no use for it.
    try reader.expect(";");
    try reader.expect("}");
    assert(reader.rest.len < length);
    assert(std.mem.findScalar(u8, alias, '"') == null);
    return alias;
}

const Reader = struct {
    rest: []const u8,

    fn after(source: []const u8, start: []const u8) Error!Reader {
        _, const rest = std.mem.cut(u8, source, start) orelse return error.BadDeclaration;
        return .{ .rest = rest };
    }

    fn skipSpace(reader: *Reader) void {
        reader.rest = std.mem.trimStart(u8, reader.rest, " \t\r\n");
    }

    fn take(reader: *Reader, text: []const u8) bool {
        assert(text.len > 0);
        reader.skipSpace();
        const length = reader.rest.len;
        reader.rest = std.mem.cutPrefix(u8, reader.rest, text) orelse return false;
        assert(reader.rest.len + text.len == length);
        return true;
    }

    fn expect(reader: *Reader, text: []const u8) Error!void {
        if (!reader.take(text)) return error.BadDeclaration;
    }

    fn word(reader: *Reader) Error![]const u8 {
        reader.skipSpace();
        const text = reader.rest;
        const end = for (text, 0..) |byte, i| {
            if (!std.ascii.isAlphanumeric(byte) and byte != '_') break i;
        } else text.len;
        if (end == 0) return error.BadDeclaration;
        reader.rest = text[end..];
        assert(end <= text.len);
        assert(reader.rest.len < text.len);
        return text[0..end];
    }

    /// Escapes aren't read, as there are none.
    fn string(reader: *Reader) Error![]const u8 {
        const length = reader.rest.len;
        try reader.expect("\"");
        const value, reader.rest = std.mem.cutScalar(u8, reader.rest, '"') orelse
            return error.BadDeclaration;
        if (std.mem.findAny(u8, value, "\\\n") != null) return error.BadDeclaration;
        assert(value.len + 2 <= length);
        assert(reader.rest.len < length);
        return value;
    }

    fn number(reader: *Reader) Error!void {
        reader.skipSpace();
        const end = std.mem.findNone(u8, reader.rest, "0123456789.") orelse reader.rest.len;
        _ = std.fmt.parseFloat(f64, reader.rest[0..end]) catch return error.BadDeclaration;
        assert(end > 0); // As there is a number.
        assert(end <= reader.rest.len);
        reader.rest = reader.rest[end..];
    }

    fn createList(
        reader: *Reader,
        arena: std.mem.Allocator,
        kind: enum { category, string },
    ) Error![]const []const u8 {
        var values: std.ArrayList([]const u8) = .empty;
        const length = reader.rest.len;
        try reader.expect("readonly");
        try reader.expect("[");
        // Ends as each turn takes a value from `rest`, or fails.
        while (!reader.take("]")) {
            switch (kind) {
                .category => {
                    try reader.expect("IconCategory.");
                    try values.append(arena, try reader.word());
                },
                .string => try values.append(arena, try reader.string()),
            }
            if (!reader.take(",")) {
                try reader.expect("]");
                break;
            }
        }
        assert(reader.rest.len < length);
        for (values.items) |value| assert(value.len <= length);
        return values.items;
    }
};
