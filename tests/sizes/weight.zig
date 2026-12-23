const phozphor = @import("phozphor");
const program = @import("program.zig");

pub fn main() void {
    program.run(&.{phozphor.find(.regular, phozphor.names[0]).?});
}
