//! Checks which icons are in programs that name none, one, ten and a whole weight, and prints how
//! large the programs are:
//!
//!     sizes <none> <one> <ten> <weight>

const std = @import("std");
const assert = std.debug.assert;
const phozphor = @import("phozphor");

const Program = struct { label: []const u8, has: [icons.len]bool };

/// The first is in `one`, the first two in `ten`, and none but `weight` has the third.
const icons = [_]phozphor.Icon{
    phozphor.regular.heart, phozphor.regular.bell, phozphor.regular.acorn,
};

const programs = [_]Program{
    .{ .label = "none", .has = .{ false, false, false } },
    .{ .label = "one", .has = .{ true, false, false } },
    .{ .label = "ten", .has = .{ true, true, false } },
    .{ .label = "a weight", .has = .{ true, true, true } },
};

pub fn main(init: std.process.Init) !void {
    const arena = init.arena.allocator();
    const args = try init.minimal.args.toSlice(arena);
    if (args.len != programs.len + 1) return error.WrongArguments;
    var none: usize = 0;
    for (programs, args[1..]) |program, path| {
        const limit: std.Io.Limit = .limited(64 * 1024 * 1024);
        const binary = try std.Io.Dir.cwd().readFileAlloc(init.io, path, arena, limit);
        assert(binary.len > 0);
        if (none == 0) none = binary.len;
        assert(binary.len >= none);
        std.debug.print("{s:>8}: {d:>9} bytes, {d:>8} more than none\n", .{
            program.label, binary.len, binary.len - none,
        });
        for (icons, program.has) |icon, is_expected| {
            // A curve's four numbers lie together, and no other icon has the same.
            const curve = for (icon.layers[0].steps) |step| {
                if (step == .curve) break step.curve;
            } else unreachable;
            const is_there = std.mem.find(u8, binary, std.mem.asBytes(&curve)) != null;
            if (is_there != is_expected) return error.WrongIcons;
        }
    }
}
