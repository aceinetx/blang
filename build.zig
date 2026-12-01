const std = @import("std");

const BCompileOptions = struct {
    name: []const u8,
    target: ?std.Build.ResolvedTarget = null,
    optimize: ?std.builtin.Optimize = null,
    root_source_file: std.Build.LazyPath,
    link_libc: bool = true,
};

fn addBLibrary(b: *std.Build, blang: *std.Build.Step.Compile, opt: BCompileOptions) *std.Build.Step.Compile {
    const run_cmd = b.addRunArtifact(blang);
    run_cmd.addFileArg(opt.root_source_file);
    const output = run_cmd.addOutputFileArg2("a.out.c", .{ .make_absolute = true });

    const lib = b.addLibrary(.{
        .name = opt.name,
        .root_module = b.createModule(.{
            .target = opt.target,
            .optimize = opt.optimize,
            .link_libc = opt.link_libc,
        }),
    });

    lib.root_module.addCSourceFile(.{
        .language = .c,
        .file = output,
    });

    lib.step.dependOn(&run_cmd.step);

    return lib;
}

fn addBExecutable(b: *std.Build, blang: *std.Build.Step.Compile, opt: BCompileOptions) *std.Build.Step.Compile {
    const run_cmd = b.addRunArtifact(blang);
    run_cmd.addFileArg(opt.root_source_file);
    const output = run_cmd.addOutputFileArg2("a.out.c", .{ .make_absolute = true });

    const lib = b.addExecutable(.{
        .name = opt.name,
        .root_module = b.createModule(.{
            .target = opt.target,
            .optimize = opt.optimize,
            .link_libc = opt.link_libc,
        }),
    });

    lib.root_module.addCSourceFile(.{
        .language = .c,
        .file = output,
    });

    lib.step.dependOn(&run_cmd.step);

    return lib;
}

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});

    // ----------------------------------------------------------

    const libblang = b.addModule("libblang", .{
        .root_source_file = b.path("libblang/root.zig"),
        .target = target,
        .optimize = optimize,
    });

    // ----------------------------------------------------------

    const exe = b.addExecutable(.{
        .name = "blang",
        .root_module = b.createModule(.{
            .target = target,
            .optimize = optimize,
            .root_source_file = b.path("blang/main.zig"),
            .imports = &.{
                .{ .name = "libblang", .module = libblang },
            },
        }),
    });

    b.installArtifact(exe);

    // ----------------------------------------------------------

    const run_step = b.step("run", "Run the app");

    const run_cmd = b.addRunArtifact(exe);
    run_step.dependOn(&run_cmd.step);

    run_cmd.step.dependOn(b.getInstallStep());

    run_cmd.addPassthruArgs();

    // ----------------------------------------------------------

    const check_step = b.step("check", "Check");
    check_step.dependOn(&exe.step);

    // ----------------------------------------------------------

    const mod_tests = b.addTest(.{
        .root_module = libblang,
    });

    const run_mod_tests = b.addRunArtifact(mod_tests);

    const test_step = b.step("test", "Run tests");
    test_step.dependOn(&run_mod_tests.step);

    // ----------------------------------------------------------

    {
        const lib = addBExecutable(b, exe, .{
            .name = "b_empty",
            .target = target,
            .optimize = optimize,
            .root_source_file = b.path("examples/empty.b"),
        });

        b.installArtifact(lib);
    }
}
