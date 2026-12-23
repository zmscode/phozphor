//! Writes `src/icons`, or checks that it is what would be written:
//!
//!     generate write <package.tgz> <folder>
//!     generate check <package.tgz> <folder>

const std = @import("std");
const generator = @import("generate.zig");
const assert = std.debug.assert;

/// The largest is under 1 MB.
const output_bytes_max = 16 * 1024 * 1024;

pub fn main(init: std.process.Init) !void {
    const arena = init.arena.allocator();
    const io = init.io;
    const args = try init.minimal.args.toSlice(arena);
    if (args.len != 4) return error.WrongArguments;
    const mode = std.meta.stringToEnum(enum { write, check }, args[1]) orelse
        return error.WrongArguments;
    const cwd = std.Io.Dir.cwd();
    const tgz = try cwd.readFileAlloc(
        io,
        args[2],
        arena,
        .limited(generator.archive.archive_bytes_max),
    );
    const files = try generator.archive.createFiles(arena, tgz);
    const outputs = try generator.createOutputs(arena, files);
    assert(outputs.len > 0);
    var folder = try cwd.openDir(io, args[3], .{});
    defer folder.close(io);
    for (outputs) |output| {
        assert(output.contents.len <= output_bytes_max);
        switch (mode) {
            .write => try folder.writeFile(io, .{
                .sub_path = output.name,
                .data = output.contents,
            }),
            .check => {
                const limit: std.Io.Limit = .limited(output_bytes_max);
                const written = try folder.readFileAlloc(io, output.name, arena, limit);
                if (!std.mem.eql(u8, written, output.contents)) {
                    std.debug.print("{s} is out of date: run zig build generate\n", .{output.name});
                    return error.OutOfDate;
                }
            },
        }
    }
}
