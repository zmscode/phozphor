//! Phosphor's package, for the tests that read its SVGs.

const std = @import("std");
const generator = @import("generator");

const Error = std.Io.Dir.ReadFileAllocError || generator.archive.Error;

/// Run from the repository's folder, which `build.zig` sees to.
pub fn createFiles(arena: std.mem.Allocator) Error!generator.archive.Files {
    const limit: std.Io.Limit = .limited(generator.archive.archive_bytes_max);
    const folder = std.Io.Dir.cwd();
    const tgz = try folder.readFileAlloc(std.testing.io, "source/core-2.1.1.tgz", arena, limit);
    std.debug.assert(tgz.len <= generator.archive.archive_bytes_max);
    const files = try generator.archive.createFiles(arena, tgz);
    std.debug.assert(files.count() > generator.weights.len * generator.icons_count);
    return files;
}
