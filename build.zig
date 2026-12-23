const std = @import("std");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});
    const phozphor = b.addModule("phozphor", .{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
    });
    // The rest needs folders that aren't in the package.
    if (b.pkg_hash.len > 0) return;

    const unit = b.step("unit", "Run the tests alone");
    addTests(b, unit, phozphor, target, optimize);
    const test_step = b.step("test", "Run every test and check");
    test_step.dependOn(unit);
    addGenerator(b, test_step);
    addSizes(b, test_step);

    test_step.dependOn(&b.addFmt(.{ .check = true, .paths = b.pathList(&.{
        "build.zig", "build.zig.zon", "examples/image", "src", "tests", "tools",
    }) }).step);

    // The example depends on this package as any program would.
    const example = b.addSystemCommand(&.{ b.graph.zig_exe, "build", "run", "--" });
    example.setCwd(b.path("examples/image"));
    _ = example.addOutputFileArg("icons.png");
    example.has_side_effects = true;
    test_step.dependOn(&example.step);
}

fn addTests(
    b: *std.Build,
    unit: *std.Build.Step,
    phozphor: *std.Build.Module,
    target: std.Build.ResolvedTarget,
    optimize: std.lang.Optimize,
) void {
    const canvas = b.createModule(.{
        .root_source_file = b.path("examples/image/canvas.zig"),
        .target = target,
        .optimize = optimize,
    });
    const generator = b.createModule(.{
        .root_source_file = b.path("tools/generate/generate.zig"),
        .target = target,
        .optimize = optimize,
    });
    const imports = [_]std.Build.Module.Import{
        .{ .name = "phozphor", .module = phozphor },
        .{ .name = "canvas", .module = canvas },
        .{ .name = "generator", .module = generator },
    };
    const tests = b.createModule(.{
        .root_source_file = b.path("tests/all.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &imports,
    });
    for ([_]*std.Build.Module{ phozphor, canvas, tests }) |module| {
        const run = b.addRunArtifact(b.addTest(.{ .root_module = module }));
        run.setCwd(b.path(".")); // Where they read `source` from.
        unit.dependOn(&run.step);
    }

    // Apart from the others, as `zig build fuzz --fuzz` runs all of what it builds.
    const parsing = b.addRunArtifact(b.addTest(.{ .root_module = b.createModule(.{
        .root_source_file = b.path("tests/svg_test.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &imports,
    }) }));
    unit.dependOn(&parsing.step);
    b.step("fuzz", "Run the tests of the SVG parser, which --fuzz fuzzes")
        .dependOn(&parsing.step);

    if (target.result.os.tag != .macos) return;
    addMac(b, tests);
    const compare = b.createModule(.{
        .root_source_file = b.path("tests/compare_all.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &imports,
    });
    addMac(b, compare);
    const run = b.addRunArtifact(b.addExecutable(.{ .name = "compare", .root_module = compare }));
    run.addFileArg(b.path("source/core-2.1.1.tgz"));
    b.step("compare", "Compare every icon with macOS's renderer").dependOn(&run.step);
}

fn addMac(b: *std.Build, module: *std.Build.Module) void {
    module.addCSourceFile(.{ .file = b.path("tests/mac.m"), .flags = &.{"-fobjc-arc"} });
    module.linkFramework("AppKit", .{});
    module.link_libc = true;
}

/// Writes `src/icons`, and checks that it is what would be written.
fn addGenerator(b: *std.Build, test_step: *std.Build.Step) void {
    // It runs here, whatever the target.
    const generator = b.addExecutable(.{
        .name = "generate",
        .root_module = b.createModule(.{
            .root_source_file = b.path("tools/generate/main.zig"),
            .target = b.graph.host,
            .optimize = .safe,
        }),
    });
    const generate = b.step("generate", "Write src/icons from Phosphor's package");
    for ([_][]const u8{ "write", "check" }, [_]*std.Build.Step{ generate, test_step }) |mode, step| {
        const run = b.addRunArtifact(generator);
        run.addArg(mode);
        run.addFileArg(b.path("source/core-2.1.1.tgz"));
        run.addDirectoryArg(b.path("src/icons"));
        run.has_side_effects = true;
        step.dependOn(&run.step);
    }
}

/// Checks that only the icons that a program names are in it.
fn addSizes(b: *std.Build, test_step: *std.Build.Step) void {
    const phozphor = b.createModule(.{
        .root_source_file = b.path("src/root.zig"),
        .target = b.graph.host,
        .optimize = .small,
    });
    const imports = [_]std.Build.Module.Import{.{ .name = "phozphor", .module = phozphor }};
    const sizes = b.addRunArtifact(b.addExecutable(.{
        .name = "sizes",
        .root_module = b.createModule(.{
            .root_source_file = b.path("tests/sizes.zig"),
            .target = b.graph.host,
            .imports = &imports,
        }),
    }));
    for ([_][]const u8{ "none", "one", "ten", "weight" }) |name| {
        sizes.addArtifactArg(b.addExecutable(.{
            .name = name,
            .root_module = b.createModule(.{
                .root_source_file = b.path(b.fmt("tests/sizes/{s}.zig", .{name})),
                .target = b.graph.host,
                .optimize = .small,
                .strip = true,
                .imports = &imports,
            }),
        }));
    }
    b.step("sizes", "Print the sizes of programs with none, one and ten icons")
        .dependOn(&sizes.step);
    test_step.dependOn(&sizes.step);
}
