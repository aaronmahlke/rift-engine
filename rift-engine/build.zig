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

    // Compile shaders when building the engine
    const compile_vert = b.addSystemCommand(&[_][]const u8{
        "glslangValidator",
        "-V",
        "src/shaders/simple.vert",
        "-o",
        "src/shaders/vert.spv",
    });

    const compile_frag = b.addSystemCommand(&[_][]const u8{
        "glslangValidator",
        "-V",
        "src/shaders/simple.frag",
        "-o",
        "src/shaders/frag.spv",
    });

    const compile_triangle_vert = b.addSystemCommand(&[_][]const u8{
        "glslangValidator",
        "-V",
        "src/shaders/triangle.vert",
        "-o",
        "src/shaders/triangle_vert.spv",
    });

    const compile_triangle_frag = b.addSystemCommand(&[_][]const u8{
        "glslangValidator",
        "-V",
        "src/shaders/triangle.frag",
        "-o",
        "src/shaders/triangle_frag.spv",
    });

    // Compile shaders as part of building the engine
    b.getInstallStep().dependOn(&compile_vert.step);
    b.getInstallStep().dependOn(&compile_frag.step);
    b.getInstallStep().dependOn(&compile_triangle_vert.step);
    b.getInstallStep().dependOn(&compile_triangle_frag.step);
}
