const std = @import("std");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});

    // Import rift-engine as a dependency
    const engine_dep = b.dependency("rift-engine", .{
        .target = target,
        .optimize = optimize,
    });
    const engine_mod = engine_dep.module("rift-engine");
    
    // Add C include paths to the engine module
    engine_mod.addIncludePath(.{ .cwd_relative = "/opt/homebrew/include" });

    // Create the game executable
    const exe = b.addExecutable(.{
        .name = "rift-game",
        .root_module = b.createModule(.{
            .root_source_file = b.path("src/main.zig"),
            .target = target,
            .optimize = optimize,
            .imports = &.{
                .{ .name = "rift-engine", .module = engine_mod },
            },
        }),
    });

    // Link C and system libraries (only once here, not in module)
    exe.linkLibC();
    exe.root_module.addIncludePath(.{ .cwd_relative = "/opt/homebrew/include" });
    exe.root_module.addLibraryPath(.{ .cwd_relative = "/opt/homebrew/lib" });
    exe.linkSystemLibrary("glfw");
    exe.linkSystemLibrary("vulkan");

    b.installArtifact(exe);

    // Run step
    const run_cmd = b.addRunArtifact(exe);
    run_cmd.step.dependOn(b.getInstallStep());

    if (b.args) |args| {
        run_cmd.addArgs(args);
    }

    const run_step = b.step("run", "Run the game");
    run_step.dependOn(&run_cmd.step);
}
