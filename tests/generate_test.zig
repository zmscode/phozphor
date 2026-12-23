//! What the generator writes, and what it refuses.

const std = @import("std");
const generator = @import("generator");
const package = @import("package.zig");
const archive = generator.archive;
const metadata = generator.metadata;
const testing = std.testing;

// Compares every file with the one in the repository, twice over, as the same package must always
// give the same bytes.
test "the generated files are those in the repository" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const gpa = arena.allocator();
    const files = try package.createFiles(gpa);
    const outputs = try generator.createOutputs(gpa, files);
    const again = try generator.createOutputs(gpa, files);
    try testing.expectEqual(15, outputs.len);
    var folder = try std.Io.Dir.cwd().openDir(testing.io, "src/icons", .{});
    defer folder.close(testing.io);
    for (outputs, again) |output, other| {
        errdefer std.debug.print("{s}\n", .{output.name});
        const limit: std.Io.Limit = .limited(4 * 1024 * 1024);
        const written = try folder.readFileAlloc(testing.io, output.name, gpa, limit);
        try testing.expect(std.mem.eql(u8, written, output.contents));
        try testing.expect(std.mem.eql(u8, other.contents, output.contents));
    }
}

const heart = "package/assets/bold/heart-bold.svg";
const icons_path = "package/dist/icons.d.ts";
const types_path = "package/dist/types.d.ts";

/// What to change in a file. Without `old`, `new` is all of it, and without either it is gone.
const Change = struct { []const u8, ?[]const u8, ?[]const u8, anyerror };

// Changes one file of the package at a time.
test "a package that isn't as expected" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const gpa = arena.allocator();
    const files = try package.createFiles(gpa);
    for ([_]Change{
        .{ heart, null, "<svg/>", error.BadElement },
        .{ heart, null, null, error.WrongCount },
        .{ "package/LICENSE", null, null, error.FileNotFound },
        .{ icons_path, null, null, error.FileNotFound },
        .{ types_path, null, null, error.FileNotFound },
        .{ icons_path, null, "", error.BadDeclaration },
        .{ types_path, null, "", error.BadDeclaration },
        .{ types_path, "NATURE", "X", error.UnknownCategory },
        .{ icons_path, "name: \"heart\"", "name: \"Heart\"", error.BadName },
        .{ icons_path, "name: \"heart\"", "name: \"\"", error.BadName },
        .{ icons_path, "name: \"heart\"", "name: \"acorn\"", error.NamedTwice },
        .{ icons_path, "name: \"caduceus\"", "name: \"acorn\"", error.NamedTwice },
        .{ icons_path, "name: \"heart\"", "name: \"hearts\"", error.UnknownFile },
        .{ "package/assets/bold/heart.svg", null, "", error.UnknownFile },
        .{ "package/assets/bold/heart-thin.svg", null, "", error.UnknownFile },
        .{ "package/assets/bold/heart-bold.png", null, "", error.UnknownFile },
        .{ "package/assets/bold/bold.svg", null, "", error.UnknownFile },
        .{ "package/assets/heart.svg", null, "", error.UnknownFile },
        .{ "package/assets/regular/no-such-icon.svg", null, "", error.UnknownFile },
        .{ "package/assets/heavy/heart-heavy.svg", null, "", error.WrongCount },
    }) |change| {
        const path, const old, const new, const expected = change;
        errdefer std.debug.print("{s} should give {t}\n", .{ path, expected });
        var changed = try files.clone(gpa);
        if (new) |text| {
            const contents = if (old) |part|
                try createReplaced(gpa, files.get(path) orelse "", part, text)
            else
                text;
            try changed.put(gpa, path, contents);
        } else try testing.expect(changed.orderedRemove(path));
        try testing.expectError(expected, generator.createOutputs(gpa, changed));
    }
}

fn createReplaced(
    gpa: std.mem.Allocator,
    text: []const u8,
    old: []const u8,
    new: []const u8,
) ![]const u8 {
    try testing.expect(std.mem.find(u8, text, old) != null);
    return std.mem.replaceOwned(u8, gpa, text, old, new);
}

test "an archive with another checksum" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    try testing.expectError(error.WrongChecksum, archive.createFiles(arena.allocator(), ""));
    try testing.expectError(error.WrongChecksum, archive.createFiles(arena.allocator(), "other"));
}

const first = "export declare const icons: readonly [{ readonly name: \"a\"; " ++
    "readonly categories: readonly [IconCategory.MAP, IconCategory.NEW]; ";

test "declarations of icons" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const icons = try metadata.createIcons(arena.allocator(), "import x;\n" ++ first ++
        "readonly pascal_name: \"A\"; readonly figma_category: FigmaCategory.MAP; " ++
        "readonly alias: { readonly name: \"b\"; readonly pascal_name: \"B\"; }; " ++
        "readonly tags: readonly [\"*new*\", \"c d\"]; readonly codepoint: 1; " ++
        "readonly published_in: 1.2; readonly updated_in: 2; }, { readonly name: \"e\"; " ++
        "readonly categories: readonly []; readonly tags: readonly []; }];\n");
    try testing.expectEqual(2, icons.len);
    try testing.expectEqualDeep(metadata.Icon{
        .name = "a",
        .alias = "b",
        .categories = &.{ "MAP", "NEW" },
        .tags = &.{ "*new*", "c d" },
    }, icons[0]);
    try testing.expectEqualDeep(metadata.Icon{
        .name = "e",
        .categories = &.{},
        .tags = &.{},
    }, icons[1]);
    for ([_][]const u8{
        "",
        first,
        first ++ "}];",
        first ++ "readonly tags: readonly []; }]",
        first ++ "readonly tags: readonly []; }]; more",
        first ++ "readonly tags: readonly []; readonly tags: readonly []; }];",
        first ++ "readonly tags: readonly [\"a\" \"b\"]; }];",
        first ++ "readonly tags: readonly [\"a\\n\"]; }];",
        first ++ "readonly tags: readonly [\"a]; }];",
        first ++ "readonly tags: readonly []; readonly colour: 1; }];",
        first ++ "readonly tags: readonly []; readonly codepoint: x; }];",
        first ++ "readonly tags: readonly []; readonly : 1; }];",
        "export declare const icons: readonly [];",
    }) |text| {
        errdefer std.debug.print("{s}\n", .{text});
        const result = metadata.createIcons(arena.allocator(), text);
        try testing.expectError(error.BadDeclaration, result);
    }
}

test "declarations of categories" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const start = "export declare enum IconCategory {";
    for ([_][]const u8{
        start ++ " MAP = \"maps & travel\", NEW_1 = \"new\" }",
        start ++ " MAP = \"maps & travel\", NEW_1 = \"new\", }",
    }) |text| {
        const categories = try metadata.createCategories(arena.allocator(), text);
        try testing.expectEqualDeep(&[_]metadata.Category{
            .{ .key = "MAP", .label = "maps & travel" },
            .{ .key = "NEW_1", .label = "new" },
        }, categories);
    }
    for ([_][]const u8{
        start ++ "}", start ++ "MAP", start ++ "MAP = 1", start ++ "A = \"a\" B = \"b\"}",
    }) |text| {
        const result = metadata.createCategories(arena.allocator(), text);
        try testing.expectError(error.BadDeclaration, result);
    }
}
