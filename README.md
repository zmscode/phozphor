# phozphor

Every [Phosphor](https://phosphoricons.com) icon as path data for Zig: 1,512 icons in six weights. It depends on the standard library alone, so any renderer can draw them, and only the icons that a program names are in its binary.

![Eight icons in the six weights](docs/icons.png)

## Add it

It needs Zig 0.17.1.

```bash
zig fetch --save=phozphor git+https://github.com/zmscode/phozphor
```

In `build.zig`:

```zig
const phozphor = b.dependency("phozphor", .{ .target = target, .optimize = optimize });
exe.root_module.addImport("phozphor", phozphor.module("phozphor"));
```

## Name an icon

```zig
const phozphor = @import("phozphor");

phozphor.regular.heart
phozphor.bold.arrow_left
phozphor.duotone.bell
phozphor.regular.@"export" // Zig keeps this word for itself.
```

The weights are `thin`, `light`, `regular`, `bold`, `fill` and `duotone`. Names are Phosphor's own, with underscores.

## Draw it

An `Icon` has layers, from the back to the front, in a square whose `side` is 256, with y going down. `draw` calls four functions of whatever it is given:

```zig
const Sink = struct {
    builder: *PathBuilder, // Yours.
    scale: f32,
    left: f32,
    top: f32,

    fn place(sink: *Sink, point: phozphor.Point) phozphor.Point {
        return .{ sink.left + point[0] * sink.scale, sink.top + point[1] * sink.scale };
    }
    pub fn moveTo(sink: *Sink, to: phozphor.Point) void {
        sink.builder.moveTo(sink.place(to));
    }
    pub fn lineTo(sink: *Sink, to: phozphor.Point) void {
        sink.builder.lineTo(sink.place(to));
    }
    /// A quadratic curve.
    pub fn curveTo(sink: *Sink, control: phozphor.Point, end: phozphor.Point) void {
        sink.builder.curveTo(sink.place(control), sink.place(end));
    }
    pub fn close(sink: *Sink) void {
        sink.builder.close();
    }
};

const icon = phozphor.regular.heart;
var sink: Sink = .{ .builder = &builder, .scale = 24 / icon.side, .left = 8, .top = 8 };
icon.draw(&sink);
```

- **Fill by the non-zero rule.** Every contour is a move, its lines and curves, and a close.
- **Draw duotone one layer at a time.** `icon.draw` sends every layer and says nothing of opacity. Duotone's back layer has an opacity of 0.2:

    ```zig
    for (phozphor.duotone.bell.layers) |layer| {
        layer.draw(&sink);
        fill(layer.opacity);
    }
    ```

- **A sink can fail.** If any of its functions returns an error union, `draw` does too, and stops at the first error.
- **The data is there too:** `layer.steps` is a slice of `move`, `line`, `curve` and `close`.

[examples/image](examples/image) is a whole program that draws the picture above.

## Find icons as a program runs

```zig
phozphor.find(.regular, "arrow-left") // ?Icon
phozphor.info("arrow-left")           // ?*const Info: its alias, categories and tags

var buffer: [32][]const u8 = undefined;
phozphor.search("calendar", &buffer)  // Names, the best first.

phozphor.names                        // All of them, sorted.
```

`search` looks in names, aliases, tags and categories. `find` puts every icon of its weight in the binary. A program that calls none of these has none of it.

## What it costs

Measured on an Apple M6 with Zig 0.17.1. The program is the one in [tests/sizes](tests/sizes), stripped, in ReleaseSmall.

| Icons | Binary | Constants in it |
| --- | ---: | ---: |
| None | 165,208 bytes | 4,924 bytes |
| One | 165,320 bytes | 6,792 bytes |
| Ten | 181,736 bytes | 16,136 bytes |
| All of a weight, by `find` | 2,020,344 bytes | 1,835,032 bytes |
| None, but `search` | 400,808 bytes | 206,224 bytes |

Binaries grow by whole pages of 16 KB, so the constants show more. An icon takes about 1 KB. `zig build sizes` prints much the same sizes, a few bytes apart as it builds them in another way, and fails if an icon is in one that didn't name it.

Build times are of the same program in Debug, by hyperfine over 10 runs:

| Icons | From nothing | After an edit |
| --- | ---: | ---: |
| None | 816 ± 6 ms | 827 ± 9 ms |
| One | 845 ± 30 ms | 826 ± 9 ms |
| Ten | 881 ± 33 ms | 827 ± 5 ms |
| All of a weight, by `find` | 2,529 ± 33 ms | 2,682 ± 121 ms |

A program that only prints a number, without this library, takes 822 ± 11 ms. Each weight given to `find` adds about 1.7 seconds to every build.

### Why the icons are packed

Each weight is a file of bytes, which the compiler decodes for the icons that are named, and a small file of Zig that declares them. These layouts were compared before the library was written, in Debug and from nothing:

| Layout, all six weights | Source | One icon | Ten icons | A whole weight |
| --- | ---: | ---: | ---: | ---: |
| Packed bytes | 4.6 MB | 882 ± 6 ms | 898 ± 7 ms | 2,791 ± 7 ms |
| Plain Zig, a file for each weight | 26 MB | 982 ± 19 ms | 996 ± 7 ms | 1,322 ± 11 ms |
| Text in Zig strings | 10.5 MB | 885 ± 8 ms | 947 ± 10 ms | 11,886 ± 43 ms |
| A file of Zig for each icon | 42 MB on disk | 1,298 ± 64 ms | 1,225 ± 9 ms | 1,577 ± 6 ms |

## How close it is

- Phosphor's cubic curves and arcs become quadratic ones that stray at most 0.1 of the 256, which is 0.02 of a pixel at 48 pixels. The tests measure this on every curve of every icon.
- Phosphor's own points stay exact, as they have two decimals at most and the bytes hold hundredths.
- `zig build compare` draws all 9,072 icons at 16, 24 and 48 pixels, and compares them with macOS's own SVG renderer. No pixel's coverage differs by more than 0.026.

## Work on it

```bash
zig build test
```

[AGENTS.md](AGENTS.md) has the rules and the other checks. `zig build generate` writes `src/icons` from Phosphor's npm package, which is in `source` with its checksum in `tools/generate/archive.zig`. The generated files are in the repository, so apps never run the generator. An SVG that it doesn't fully understand is an error that names the file.

## Licence

phozphor is under the [MIT licence](LICENSE). The icons are © 2023 Phosphor Icons, under [their own MIT licence](src/icons/LICENSE), whose notice must be kept too. See [THIRD_PARTY.md](THIRD_PARTY.md).
