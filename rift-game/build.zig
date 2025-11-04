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

    // Helper function to create an example executable
    const createExample = struct {
        fn func(
            builder: *std.Build,
            name: []const u8,
            source: []const u8,
            tgt: std.Build.ResolvedTarget,
            opt: std.builtin.OptimizeMode,
            eng_mod: *std.Build.Module,
        ) *std.Build.Step.Compile {
            const exe = builder.addExecutable(.{
                .name = name,
                .root_module = builder.createModule(.{
                    .root_source_file = builder.path(source),
                    .target = tgt,
                    .optimize = opt,
                    .imports = &.{
                        .{ .name = "rift-engine", .module = eng_mod },
                    },
                }),
            });

            // Link C and system libraries
            exe.linkLibC();
            exe.root_module.addIncludePath(.{ .cwd_relative = "/opt/homebrew/include" });
            exe.root_module.addLibraryPath(.{ .cwd_relative = "/opt/homebrew/lib" });
            exe.linkSystemLibrary("glfw");
            exe.linkSystemLibrary("vulkan");

            return exe;
        }
    }.func;

    // Create examples
    const basic_shapes = createExample(b, "basic_shapes", "examples/basic_shapes.zig", target, optimize, engine_mod);
    const cubes_10k = createExample(b, "10k_cubes", "examples/10k_cubes.zig", target, optimize, engine_mod);

    // Install examples
    const install_basic_shapes = b.addInstallArtifact(basic_shapes, .{});
    const install_10k_cubes = b.addInstallArtifact(cubes_10k, .{});

    // Default install step installs all examples
    // Shaders are already compiled by engine's build and embedded via @embedFile
    b.getInstallStep().dependOn(&install_basic_shapes.step);
    b.getInstallStep().dependOn(&install_10k_cubes.step);

    // Run steps for each example
    const run_basic_shapes = b.addRunArtifact(basic_shapes);
    run_basic_shapes.step.dependOn(&install_basic_shapes.step);
    const run_basic_shapes_step = b.step("run-basic-shapes", "Run the basic shapes example");
    run_basic_shapes_step.dependOn(&run_basic_shapes.step);

    const run_10k_cubes = b.addRunArtifact(cubes_10k);
    run_10k_cubes.step.dependOn(&install_10k_cubes.step);
    const run_10k_cubes_step = b.step("run-10k-cubes", "Run the 10k cubes stress test");
    run_10k_cubes_step.dependOn(&run_10k_cubes.step);

    // Default "run" command runs basic shapes
    const run_step = b.step("run", "Run the basic shapes example (default)");
    run_step.dependOn(&run_basic_shapes.step);
}
