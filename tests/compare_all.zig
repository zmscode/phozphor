//! Compares every icon with macOS's renderer, which takes too long for each run of the tests.

const std = @import("std");
const compare = @import("compare.zig");
const generator = @import("generator");
const phozphor = @import("phozphor");

pub fn main(init: std.process.Init) !void {
    const arena = init.arena.allocator();
    const args = try init.minimal.args.toSlice(arena);
    if (args.len != 2) return error.WrongArguments;
    const limit: std.Io.Limit = .limited(generator.archive.archive_bytes_max);
    const tgz = try std.Io.Dir.cwd().readFileAlloc(init.io, args[1], arena, limit);
    const files = try generator.archive.createFiles(arena, tgz);
    std.debug.assert(phozphor.names.len == generator.icons_count);
    var worst: f32 = 0;
    inline for (comptime std.enums.values(phozphor.Weight)) |weight| {
        const apart = try compare.createReport(init.gpa, files, weight, phozphor.names);
        std.debug.print("{t}: {d} icons, at most {d:.4} apart\n", .{
            weight, phozphor.names.len, apart,
        });
        worst = @max(worst, apart);
    }
    std.debug.assert(worst > 0); // No two renderers are that alike.
    if (worst > compare.apart_max) return error.TooFarApart;
}
