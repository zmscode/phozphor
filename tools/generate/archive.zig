//! Reads Phosphor's npm package in memory. Nothing in it is unpacked to disk or run.

const std = @import("std");
const assert = std.debug.assert;

pub const version = "2.1.1";
const checksum = "313332be6190b724da24107addd781799b48bf76b13963f24501112ffe1baadd";

/// The package is 1.4 MB, and its largest file 0.6 MB.
pub const archive_bytes_max = 16 * 1024 * 1024;
const file_bytes_max = 1024 * 1024;

pub const Error = error{ BadArchive, ListedTwice, OutOfMemory, WrongChecksum };

/// The contents of the files that icons are made from, by their paths in the package.
pub const Files = std.StringArrayHashMapUnmanaged([]const u8);

pub fn createFiles(arena: std.mem.Allocator, tgz: []const u8) Error!Files {
    var digest: [32]u8 = undefined;
    std.crypto.hash.sha2.Sha256.hash(tgz, &digest, .{});
    var expected: [32]u8 = undefined;
    const bytes = std.fmt.hexToBytes(&expected, checksum) catch unreachable; // It is a constant.
    assert(bytes.len == digest.len);
    if (!std.mem.eql(u8, &digest, &expected)) return error.WrongChecksum;

    var input: std.Io.Reader = .fixed(tgz);
    const window = try arena.alloc(u8, std.compress.flate.max_window_len);
    var decompress: std.compress.flate.Decompress = .init(&input, .gzip, window);
    var name_buffer: [1024]u8 = undefined;
    var link_buffer: [1024]u8 = undefined;
    var entries: std.tar.Iterator = .init(&decompress.reader, .{
        .file_name_buffer = &name_buffer,
        .link_name_buffer = &link_buffer,
    });
    var files: Files = .empty;
    // Bounded by the archive, whose checksum is known.
    while (entries.next() catch return error.BadArchive) |entry| {
        // The rest isn't used, such as `dist/index.umd.js`, which is listed twice.
        if (entry.kind == .directory or !isUsed(entry.name)) continue;
        if (entry.kind != .file) return fail(entry.name, error.BadArchive);
        if (entry.size > file_bytes_max) return fail(entry.name, error.BadArchive);
        const found = try files.getOrPut(arena, try arena.dupe(u8, entry.name));
        if (found.found_existing) return fail(entry.name, error.ListedTwice);
        var contents: std.Io.Writer.Allocating = .init(arena);
        entries.streamRemaining(entry, &contents.writer) catch |err| switch (err) {
            error.WriteFailed => return error.OutOfMemory, // All that can fail in this writer.
            error.ReadFailed, error.EndOfStream => return fail(entry.name, error.BadArchive),
        };
        found.value_ptr.* = contents.written();
        assert(found.value_ptr.len == entry.size);
    }
    assert(files.count() > 0); // As the checksum is right.
    return files;
}

fn isUsed(name: []const u8) bool {
    assert(name.len > 0);
    if (std.mem.startsWith(u8, name, "package/assets/")) return true;
    for ([_][]const u8{
        "package/LICENSE", "package/dist/icons.d.ts", "package/dist/types.d.ts",
    }) |used| if (std.mem.eql(u8, name, used)) return true;
    return false;
}

/// Names the file that an error is about, but not in the tests, which cause many.
pub fn fail(name: []const u8, err: anytype) @TypeOf(err) {
    if (!@import("builtin").is_test) std.debug.print("{s}: {t}\n", .{ name, err });
    return err;
}
