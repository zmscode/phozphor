---
name: phozphor
description: Add, name, draw and look up Phosphor icons in Zig 0.17 with the phozphor package. Use when an agent needs icons in a Zig app or renderer, a sink for icon paths, duotone layers, or a search for an icon by name, tag or category; or when it works on phozphor itself, such as its generator or a new version of Phosphor.
---

# Phosphor icons in Zig

`phozphor` has all 1,512 Phosphor icons in six weights, as moves, lines and quadratic curves. It draws nothing itself: an icon calls four functions of a sink that the app provides.

## Add the dependency

```sh
zig fetch --save=phozphor git+https://github.com/zmscode/phozphor
```

```zig
const phozphor = b.dependency("phozphor", .{ .target = target, .optimize = optimize });
exe.root_module.addImport("phozphor", phozphor.module("phozphor"));
```

## Find an icon's name

Never guess a name: many differ from other sets. Search `src/icons/names.zig`, in the package's folder under `zig-pkg` or in this repository, for a word. Each entry has its name, an older alias, categories and tags. This prints the names of those that match:

```sh
sed -n '/^pub const infos/,$p' src/icons/names.zig | awk -v RS='    },\n' '/calendar/' | grep ' \.name'
```

Then write it as `phozphor.<weight>.<name>`:

- Weights: `thin`, `light`, `regular`, `bold`, `fill`, `duotone`. All have the same names.
- Hyphens become underscores: `arrow-left` is `phozphor.regular.arrow_left`.
- Leave out the weight: `heart-bold` is `phozphor.bold.heart`.
- Quote words that Zig keeps: `phozphor.regular.@"export"`, `phozphor.regular.@"union"`.
- An alias isn't a declaration. Only `find`, `info` and `search` know them.

## Draw

```zig
const Sink = struct {
    pub fn moveTo(sink: *Sink, to: [2]f32) void {}
    pub fn lineTo(sink: *Sink, to: [2]f32) void {}
    pub fn curveTo(sink: *Sink, control: [2]f32, end: [2]f32) void {}
    pub fn close(sink: *Sink) void {}
};

phozphor.regular.heart.draw(&sink);
```

- Points are in a square from 0 to `icon.side`, which is 256, with y going down. **The sink scales and places them:** `origin + point * size / icon.side`.
- `curveTo` is a quadratic curve and gets **the control point first**. Some builders want the end first, and would draw a wrong shape without an error.
- Fill by the non-zero rule. Don't stroke: the weight is in the shape.
- For `duotone`, draw and fill each of `icon.layers` on its own, with its `opacity`. `icon.draw` leaves the opacity out, and the icon comes out solid.
- The sink's functions return nothing or an error union. With an error union, write `try icon.draw(&sink)`.

[examples/image/canvas.zig](examples/image/canvas.zig) is a whole sink.

## Look up at run time

| Call | Gives | In the binary |
| --- | --- | --- |
| `phozphor.find(.regular, "arrow-left")` | `?Icon` | Every icon of that weight, 1.8 MB |
| `phozphor.search("calendar", &buffer)` | Names, the best first, as many as fit | Names and tags, 0.2 MB |
| `phozphor.info("arrow-left")` | `?*const Info` | Names and tags |
| `phozphor.names` | Every name, sorted | Names |

These take Phosphor's names, with hyphens. Use `find` only when the name isn't known until the program runs, as in an icon picker: each weight also adds about 1.7 seconds to every build. For a fixed set, make an array of the icons that are named.

## Work on phozphor

Read [AGENTS.md](AGENTS.md) first. `src/icons` is generated: never edit it.

For a new version of Phosphor:

1. Put its npm package in `source`, and remove the old one.
2. Change `version` and `checksum` in `tools/generate/archive.zig`, `icons_count` in `tools/generate/generate.zig`, and the package's file name in `build.zig` and `tests/package.zig`.
3. Run `zig build generate`. If it refuses a file, teach the parser what is new, with a test. Never skip the file.
4. Update the counts in the tests, and `THIRD_PARTY.md` and the README.
5. Run `zig build test`, `zig build compare` and `guardian check`.
