const std = @import("std");
const RiftEngine = @import("rift-engine");

pub fn main() !void {
    var gpa = std.heap.GeneralPurposeAllocator(.{}){};
    defer _ = gpa.deinit();
    const allocator = gpa.allocator();

    // Initialize engine
    const engine = try RiftEngine.Engine.init(allocator, .{
        .window_width = 800,
        .window_height = 600,
        .window_title = "Rift Game - 10k Cubes",
        .enable_validation = false,
    });
    defer engine.deinit();

    // Define cube vertices (8 corners with 3D positions and colors)
    const vertices = [_]RiftEngine.Vertex{
        // Front face (red-ish)
        .{ .position = .{ -0.5, -0.5, 0.5 }, .color = .{ 1.0, 0.0, 0.0 } },
        .{ .position = .{ 0.5, -0.5, 0.5 }, .color = .{ 1.0, 0.5, 0.0 } },
        .{ .position = .{ 0.5, 0.5, 0.5 }, .color = .{ 1.0, 1.0, 0.0 } },
        .{ .position = .{ -0.5, 0.5, 0.5 }, .color = .{ 1.0, 0.0, 0.5 } },
        // Back face (blue-ish)
        .{ .position = .{ -0.5, -0.5, -0.5 }, .color = .{ 0.0, 0.0, 1.0 } },
        .{ .position = .{ 0.5, -0.5, -0.5 }, .color = .{ 0.0, 0.5, 1.0 } },
        .{ .position = .{ 0.5, 0.5, -0.5 }, .color = .{ 0.5, 1.0, 1.0 } },
        .{ .position = .{ -0.5, 0.5, -0.5 }, .color = .{ 0.5, 0.0, 1.0 } },
    };

    // Define indices for cube (36 indices = 12 triangles = 6 faces)
    const indices = [_]u16{
        0, 1, 2, 2, 3, 0, // Front
        1, 5, 6, 6, 2, 1, // Right
        5, 4, 7, 7, 6, 5, // Back
        4, 0, 3, 3, 7, 4, // Left
        3, 2, 6, 6, 7, 3, // Top
        4, 5, 1, 1, 0, 4, // Bottom
    };

    // Create mesh resource
    const cube_mesh = try engine.createMesh(&vertices, &indices);

    // Create material resource
    const material = try engine.createMaterial(.{
        .color = .{ 1.0, 1.0, 1.0, 1.0 },
        .shader = "default",
    });

    // Create world and spawn 10,164 cubes (22x22x21 grid)
    var world = try engine.createWorld();
    defer world.deinit();

    std.log.info("Spawning 10,164 cubes...", .{});

    const grid_x = 22;
    const grid_y = 22;
    const grid_z = 21;
    const total_cubes = grid_x * grid_y * grid_z;

    for (0..total_cubes) |i| {
        const entity = try world.spawn();

        // Calculate grid position (matches shader calculation for consistency)
        const x = i % grid_x;
        const y = (i / grid_x) % grid_y;
        const z = i / (grid_x * grid_y);

        const pos_x = @as(f32, @floatFromInt(x)) * 3.0 - @as(f32, @floatFromInt(grid_x - 1)) * 1.5;
        const pos_y = @as(f32, @floatFromInt(y)) * 3.0 - @as(f32, @floatFromInt(grid_y - 1)) * 1.5;
        const pos_z = @as(f32, @floatFromInt(z)) * 3.0 - @as(f32, @floatFromInt(grid_z - 1)) * 1.5;

        try world.set(entity, .transform, RiftEngine.Transform{
            .position = .{ pos_x, pos_y, pos_z },
        });
        try world.set(entity, .mesh, RiftEngine.components.MeshComponent{
            .mesh = cube_mesh,
        });
        try world.set(entity, .material, RiftEngine.components.MaterialComponent{
            .material = material,
        });
    }

    std.log.info("Spawned {} cubes successfully!", .{total_cubes});
    std.log.info("Press ESC to exit.", .{});

    // FPS tracking
    var frame_count: u32 = 0;
    var last_fps_time = std.time.milliTimestamp();

    // Main render loop
    while (engine.isRunning()) {
        var frame = try engine.beginFrame();
        defer frame.end();

        try frame.renderWorld(world);

        // FPS counter
        frame_count += 1;
        const current_time = std.time.milliTimestamp();
        if (current_time - last_fps_time >= 1000) {
            const current_fps = @as(f32, @floatFromInt(frame_count)) * 1000.0 / @as(f32, @floatFromInt(current_time - last_fps_time));
            std.log.info("FPS: {d:.1}", .{current_fps});
            frame_count = 0;
            last_fps_time = current_time;
        }
    }

    std.log.info("Shutting down...", .{});
}
