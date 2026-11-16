const std = @import("std");

pub fn build(b: *std.Build) void {
    const mod = b.addModule("zeb", .{
        .root_source_file = b.path("src/zeb.zig"),
        .target = b.standardTargetOptions(.{}),
        .optimize = b.standardOptimizeOption(.{}),
    });

    const exe = b.addExecutable(.{
        .name = "zeb",
        .root_module = mod,
        .version = std.SemanticVersion.parse(@import("build.zig.zon").version) catch unreachable,
    });
    b.installArtifact(exe);

    const run = b.addRunArtifact(exe);
    run.addPassthruArgs();
    b.step("run", "Run zeb").dependOn(&run.step);

    const tests = b.addTest(.{ .root_module = mod });
    const run_tests = b.addRunArtifact(tests);
    b.step("test", "Run tests").dependOn(&run_tests.step);
}
