const std = @import("std");
const Translator = @import("translate_c").Translator;

const BModuleOptions = struct {
    target: std.Build.ResolvedTarget,
    optimize: std.builtin.Optimize,
    root_source_file: std.Build.LazyPath,
    link_libc: bool = true,
};

fn addBModule(b: *std.Build, blang: *std.Build.Step.Compile, translate_c: *std.Build.Dependency, opt: BModuleOptions) *std.Build.Module {
    const run_cmd = b.addRunArtifact(blang);
    run_cmd.addFileArg(opt.root_source_file);
    const output = run_cmd.addOutputFileArg2("a.out.c", .{ .make_absolute = true });

    const t: Translator = .init(translate_c, .{
        .c_source_file = output,
        .target = opt.target,
        .optimize = opt.optimize,
        .link_libc = opt.link_libc,
    });

    const mod: *std.Build.Module = t.mod;

    return mod;
}

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});

    // ----------------------------------------------------------

    const translate_c = b.dependency("translate_c", .{});

    // ----------------------------------------------------------

    const libblang = b.addModule("libblang", .{
        .root_source_file = b.path("libblang/root.zig"),
        .target = target,
        .optimize = optimize,
    });

    // ----------------------------------------------------------

    const blang = b.addExecutable(.{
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

    b.installArtifact(blang);

    // ----------------------------------------------------------

    const zig_b_interop_mod = addBModule(b, blang, translate_c, .{
        .target = target,
        .optimize = optimize,
        .root_source_file = b.path("examples/zig_b_interop/module.b"),
    });

    const zig_b_interop_exe = b.addExecutable(.{
        .name = "zig_b_interop",
        .root_module = b.createModule(.{
            .target = target,
            .optimize = optimize,
            .root_source_file = b.path("examples/zig_b_interop/root.zig"),
            .imports = &.{
                .{ .name = "b", .module = zig_b_interop_mod },
            },
        }),
    });

    b.installArtifact(zig_b_interop_exe);

    // ----------------------------------------------------------

    const run_step = b.step("run", "Run the app");

    const run_cmd = b.addRunArtifact(blang);
    run_step.dependOn(&run_cmd.step);

    run_cmd.step.dependOn(b.getInstallStep());

    run_cmd.addPassthruArgs();

    // ----------------------------------------------------------

    const check_step = b.step("check", "Check");
    check_step.dependOn(&blang.step);

    // ----------------------------------------------------------

    const test_modules: []const *std.Build.Module = &.{
        libblang,
        zig_b_interop_exe.root_module,
    };

    const test_step = b.step("test", "Run tests");

    for (test_modules) |mod| {
        const mod_tests = b.addTest(.{
            .root_module = mod,
        });

        const run_mod_tests = b.addRunArtifact(mod_tests);

        test_step.dependOn(&run_mod_tests.step);
    }
}
