const std = @import("std");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});

    // Create the rift-engine module
    _ = b.addModule("rift-engine", .{
        .root_source_file = b.path("src/engine.zig"),
        .target = target,
        .optimize = optimize,
    });

    // Compile shaders
    const shader_output_dir = b.fmt("{s}/shaders", .{b.install_prefix});

    // Create shader output directory
    const mkdir_cmd = b.addSystemCommand(&[_][]const u8{
        "mkdir",
        "-p",
        shader_output_dir,
    });

    // Vertex shader
    const vert_out = b.fmt("{s}/vert.spv", .{shader_output_dir});
    const compile_vert = b.addSystemCommand(&[_][]const u8{
        "glslangValidator",
        "-V",
        "src/shaders/triangle.vert",
        "-o",
        vert_out,
    });
    compile_vert.step.dependOn(&mkdir_cmd.step);

    // Fragment shader
    const frag_out = b.fmt("{s}/frag.spv", .{shader_output_dir});
    const compile_frag = b.addSystemCommand(&[_][]const u8{
        "glslangValidator",
        "-V",
        "src/shaders/triangle.frag",
        "-o",
        frag_out,
    });
    compile_frag.step.dependOn(&mkdir_cmd.step);

    // Install shaders
    b.getInstallStep().dependOn(&compile_vert.step);
    b.getInstallStep().dependOn(&compile_frag.step);
}
