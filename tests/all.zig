const builtin = @import("builtin");

test {
    _ = @import("generate_test.zig");
    _ = @import("icons_test.zig");
    if (builtin.os.tag == .macos) _ = @import("render_test.zig");
}
