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
        .window_title = "Rift Engine - Basic Shapes",
        .enable_validation = false,
    });
    defer engine.deinit();

    // Create cube mesh
    const cube_verts = RiftEngine.shapes.cube();
    const cube_idx = RiftEngine.shapes.cubeIndices();
    const cube_mesh = try engine.createMesh(&cube_verts, &cube_idx);

    // Create world
    var world = try engine.createWorld();
    defer world.deinit();

    // Create sphere mesh
    const sphere_data = try RiftEngine.shapes.sphere(allocator, 32);
    defer sphere_data.deinit(allocator);
    const sphere_mesh = try engine.createMesh(sphere_data.vertices, sphere_data.indices);

    // Spawn cube (left)
    const cube_entity = try world.spawn();
    try world.set(cube_entity, .transform, RiftEngine.Transform{
        .position = .{ -1.5, 0, -5 },
    });
    try world.set(cube_entity, .mesh, RiftEngine.components.MeshComponent{
        .mesh = cube_mesh,
    });

    // Spawn sphere (right)
    const sphere_entity = try world.spawn();
    try world.set(sphere_entity, .transform, RiftEngine.Transform{
        .position = .{ 1.5, 0, -5 },
    });
    try world.set(sphere_entity, .mesh, RiftEngine.components.MeshComponent{
        .mesh = sphere_mesh,
    });

    std.log.info("Spawned cube and sphere!", .{});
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

