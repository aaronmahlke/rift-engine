const std = @import("std");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});

    // Compile shaders FIRST - before creating the module
    const compile_vert = b.addSystemCommand(&[_][]const u8{
        "glslangValidator",
        "-V",
        b.pathFromRoot("src/shaders/simple.vert"),
        "-o",
        b.pathFromRoot("src/shaders/vert.spv"),
    });

    const compile_frag = b.addSystemCommand(&[_][]const u8{
        "glslangValidator",
        "-V",
        b.pathFromRoot("src/shaders/simple.frag"),
        "-o",
        b.pathFromRoot("src/shaders/frag.spv"),
    });

    const compile_triangle_vert = b.addSystemCommand(&[_][]const u8{
        "glslangValidator",
        "-V",
        b.pathFromRoot("src/shaders/triangle.vert"),
        "-o",
        b.pathFromRoot("src/shaders/triangle_vert.spv"),
    });

    const compile_triangle_frag = b.addSystemCommand(&[_][]const u8{
        "glslangValidator",
        "-V",
        b.pathFromRoot("src/shaders/triangle.frag"),
        "-o",
        b.pathFromRoot("src/shaders/triangle_frag.spv"),
    });

    // Compile text shaders
    const compile_text_vert = b.addSystemCommand(&[_][]const u8{
        "glslangValidator",
        "-V",
        b.pathFromRoot("src/shaders/text.vert"),
        "-o",
        b.pathFromRoot("src/shaders/text_vert.spv"),
    });

    const compile_text_frag = b.addSystemCommand(&[_][]const u8{
        "glslangValidator",
        "-V",
        b.pathFromRoot("src/shaders/text.frag"),
        "-o",
        b.pathFromRoot("src/shaders/text_frag.spv"),
    });

    // Compile UI rect shaders
    const compile_ui_rect_vert = b.addSystemCommand(&[_][]const u8{
        "glslangValidator",
        "-V",
        b.pathFromRoot("src/shaders/ui_rect.vert"),
        "-o",
        b.pathFromRoot("src/shaders/ui_rect_vert.spv"),
    });

    const compile_ui_rect_frag = b.addSystemCommand(&[_][]const u8{
        "glslangValidator",
        "-V",
        b.pathFromRoot("src/shaders/ui_rect.frag"),
        "-o",
        b.pathFromRoot("src/shaders/ui_rect_frag.spv"),
    });

    // Compile rasterized text shaders (FreeType)
    const compile_text_raster_vert = b.addSystemCommand(&[_][]const u8{
        "glslangValidator",
        "-V",
        b.pathFromRoot("src/shaders/text_raster.vert"),
        "-o",
        b.pathFromRoot("src/shaders/text_raster_vert.spv"),
    });

    const compile_text_raster_frag = b.addSystemCommand(&[_][]const u8{
        "glslangValidator",
        "-V",
        b.pathFromRoot("src/shaders/text_raster.frag"),
        "-o",
        b.pathFromRoot("src/shaders/text_raster_frag.spv"),
    });

    // Create a step that compiles all shaders
    const compile_shaders_step = b.step("compile-shaders", "Compile all shaders");
    compile_shaders_step.dependOn(&compile_vert.step);
    compile_shaders_step.dependOn(&compile_frag.step);
    compile_shaders_step.dependOn(&compile_triangle_vert.step);
    compile_shaders_step.dependOn(&compile_triangle_frag.step);
    compile_shaders_step.dependOn(&compile_text_vert.step);
    compile_shaders_step.dependOn(&compile_text_frag.step);
    compile_shaders_step.dependOn(&compile_ui_rect_vert.step);
    compile_shaders_step.dependOn(&compile_ui_rect_frag.step);
    compile_shaders_step.dependOn(&compile_text_raster_vert.step);
    compile_shaders_step.dependOn(&compile_text_raster_frag.step);

    // Make default build run shader compilation first
    b.default_step.dependOn(compile_shaders_step);
    
    // Create the rift-engine module AFTER shaders are compiled
    const engine_mod = b.addModule("rift-engine", .{
        .root_source_file = b.path("src/engine.zig"),
        .target = target,
        .optimize = optimize,
    });
    
    // Add src/ to C include path for vendor libraries (stb_image)
    engine_mod.addIncludePath(b.path("src"));
    
    // Link system libraries
    engine_mod.linkSystemLibrary("freetype", .{});
    
    // Add FreeType include path (for Zig bindings)
    // FreeType headers are typically in /usr/local/include or /opt/homebrew/include
    const native_os = @import("builtin").target.os.tag;
    if (native_os == .macos) {
        engine_mod.addIncludePath(.{ .cwd_relative = "/opt/homebrew/include/freetype2" });
        engine_mod.addIncludePath(.{ .cwd_relative = "/opt/homebrew/include" });
    } else {
        engine_mod.addIncludePath(.{ .cwd_relative = "/usr/include/freetype2" });
        engine_mod.addIncludePath(.{ .cwd_relative = "/usr/include" });
    }
}
