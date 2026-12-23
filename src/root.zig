//! Every Phosphor icon as path data.
//!
//!     const phozphor = @import("phozphor");
//!     phozphor.regular.heart.draw(&sink);
//!     phozphor.bold.arrow_left.draw(&sink);
//!     for (phozphor.duotone.bell.layers) |layer| layer.draw(&sink);
//!
//! Only the icons that a program names are in its binary.

const catalogue = @import("catalogue.zig");
const icon = @import("icon.zig");

pub const Icon = icon.Icon;
pub const Layer = icon.Layer;
pub const Point = icon.Point;
pub const Step = icon.Step;

pub const thin = @import("icons/thin.zig");
pub const light = @import("icons/light.zig");
pub const regular = @import("icons/regular.zig");
pub const bold = @import("icons/bold.zig");
pub const fill = @import("icons/fill.zig");
pub const duotone = @import("icons/duotone.zig");

pub const Weight = catalogue.Weight;
pub const Category = catalogue.Category;
pub const Info = catalogue.Info;
pub const names = catalogue.names;
pub const find = catalogue.find;
pub const info = catalogue.info;
pub const search = catalogue.search;

// Zig runs the tests only of files that a test names.
test {
    _ = catalogue;
    _ = icon;
    _ = @import("unpack.zig");
}
