const std = @import("std");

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
}
