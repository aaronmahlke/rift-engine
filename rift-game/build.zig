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

            // Make compilation wait for shader compilation
            const engine_builder = eng_mod.owner;
            if (engine_builder.top_level_steps.get("compile-shaders")) |shader_step| {
                exe.step.dependOn(&shader_step.step);
            }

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
    const text_demo = createExample(b, "text_demo", "examples/text_demo.zig", target, optimize, engine_mod);
    const text_runtime = createExample(b, "text_runtime", "examples/text_runtime.zig", target, optimize, engine_mod);
    const text_debug = createExample(b, "text_debug", "examples/text_debug.zig", target, optimize, engine_mod);
    const glyph_test = createExample(b, "glyph_test", "examples/glyph_test.zig", target, optimize, engine_mod);
    const text_zoom = createExample(b, "text_zoom", "examples/text_zoom.zig", target, optimize, engine_mod);
    const ui_boxes = createExample(b, "ui_boxes", "examples/ui_boxes.zig", target, optimize, engine_mod);
    const block_layout = createExample(b, "block_layout", "examples/block_layout.zig", target, optimize, engine_mod);
    const builder_demo = createExample(b, "builder_demo", "examples/builder_demo.zig", target, optimize, engine_mod);
    const flexbox_demo = createExample(b, "flexbox_demo", "examples/flexbox_demo.zig", target, optimize, engine_mod);
    const color_test = createExample(b, "color_test", "examples/color_test.zig", target, optimize, engine_mod);
    const event_demo = createExample(b, "event_demo", "examples/event_demo.zig", target, optimize, engine_mod);

    // Install examples
    const install_basic_shapes = b.addInstallArtifact(basic_shapes, .{});
    const install_10k_cubes = b.addInstallArtifact(cubes_10k, .{});
    const install_text_demo = b.addInstallArtifact(text_demo, .{});
    const install_text_runtime = b.addInstallArtifact(text_runtime, .{});
    const install_text_debug = b.addInstallArtifact(text_debug, .{});
    const install_glyph_test = b.addInstallArtifact(glyph_test, .{});
    const install_text_zoom = b.addInstallArtifact(text_zoom, .{});
    const install_ui_boxes = b.addInstallArtifact(ui_boxes, .{});
    const install_block_layout = b.addInstallArtifact(block_layout, .{});
    const install_builder_demo = b.addInstallArtifact(builder_demo, .{});
    const install_flexbox_demo = b.addInstallArtifact(flexbox_demo, .{});
    const install_color_test = b.addInstallArtifact(color_test, .{});
    const install_event_demo = b.addInstallArtifact(event_demo, .{});

    // Default install step installs all examples
    // Shaders are already compiled by engine's build and embedded via @embedFile
    b.getInstallStep().dependOn(&install_basic_shapes.step);
    b.getInstallStep().dependOn(&install_10k_cubes.step);
    b.getInstallStep().dependOn(&install_text_demo.step);
    b.getInstallStep().dependOn(&install_text_runtime.step);
    b.getInstallStep().dependOn(&install_text_debug.step);
    b.getInstallStep().dependOn(&install_glyph_test.step);
    b.getInstallStep().dependOn(&install_text_zoom.step);
    b.getInstallStep().dependOn(&install_ui_boxes.step);
    b.getInstallStep().dependOn(&install_block_layout.step);
    b.getInstallStep().dependOn(&install_builder_demo.step);
    b.getInstallStep().dependOn(&install_flexbox_demo.step);
    b.getInstallStep().dependOn(&install_color_test.step);
    b.getInstallStep().dependOn(&install_event_demo.step);

    // Run steps for each example
    const run_basic_shapes = b.addRunArtifact(basic_shapes);
    run_basic_shapes.step.dependOn(&install_basic_shapes.step);
    const run_basic_shapes_step = b.step("run-basic-shapes", "Run the basic shapes example");
    run_basic_shapes_step.dependOn(&run_basic_shapes.step);

    const run_10k_cubes = b.addRunArtifact(cubes_10k);
    run_10k_cubes.step.dependOn(&install_10k_cubes.step);
    const run_10k_cubes_step = b.step("run-10k-cubes", "Run the 10k cubes stress test");
    run_10k_cubes_step.dependOn(&run_10k_cubes.step);

    const run_text_demo = b.addRunArtifact(text_demo);
    run_text_demo.step.dependOn(&install_text_demo.step);
    const run_text_demo_step = b.step("run-text-demo", "Run the text rendering demo");
    run_text_demo_step.dependOn(&run_text_demo.step);

    const run_text_runtime = b.addRunArtifact(text_runtime);
    run_text_runtime.step.dependOn(&install_text_runtime.step);
    const run_text_runtime_step = b.step("run-text-runtime", "Run the runtime MSDF text demo");
    run_text_runtime_step.dependOn(&run_text_runtime.step);

    const run_text_debug = b.addRunArtifact(text_debug);
    run_text_debug.step.dependOn(&install_text_debug.step);
    const run_text_debug_step = b.step("run-text-debug", "Run the text debug example");
    run_text_debug_step.dependOn(&run_text_debug.step);
    
    const run_event_demo = b.addRunArtifact(event_demo);
    run_event_demo.step.dependOn(&install_event_demo.step);
    const run_event_demo_step = b.step("run-event-demo", "Run the event system demo");
    run_event_demo_step.dependOn(&run_event_demo.step);

    // Default "run" command runs basic shapes
    const run_step = b.step("run", "Run the basic shapes example (default)");
    run_step.dependOn(&run_basic_shapes.step);
}
