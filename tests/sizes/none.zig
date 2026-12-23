const phozphor = @import("phozphor");
const icons = [_]phozphor.Icon{};

pub fn main() void {
    @import("program.zig").run(&icons);
}
