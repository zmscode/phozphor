const phozphor = @import("phozphor");
const icons = [_]phozphor.Icon{phozphor.regular.heart};

pub fn main() void {
    @import("program.zig").run(&icons);
}
