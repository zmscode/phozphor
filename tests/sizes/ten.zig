const phozphor = @import("phozphor");
const icons = [_]phozphor.Icon{
    phozphor.regular.heart,
    phozphor.regular.arrow_left,
    phozphor.regular.bell,
    phozphor.regular.house,
    phozphor.regular.gear,
    phozphor.regular.x,
    phozphor.regular.trash,
    phozphor.regular.user,
    phozphor.regular.magnifying_glass,
    phozphor.regular.cloud_sun,
};

pub fn main() void {
    @import("program.zig").run(&icons);
}
