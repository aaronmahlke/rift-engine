const std = @import("std");
const engine = @import("rift-engine");
const ui = engine.ui;

pub fn main() !void {
    var gpa = std.heap.GeneralPurposeAllocator(.{}){};
    defer _ = gpa.deinit();
    const allocator = gpa.allocator();

    // Initialize engine
    const eng = try engine.Engine.init(allocator, .{
        .window_width = 1280,
        .window_height = 720,
        .window_title = "Builder API Demo",
        .enable_validation = true,
    });
    defer eng.deinit();

    std.log.info("Builder API Demo - declarative UI construction", .{});

    // Create ID generator and builder
    var id_gen = ui.ElementIdGenerator.init();
    var builder = ui.Builder.init(allocator, &id_gen);

    // Declarative UI tree construction!
    const root = try builder.box(.{
        .width = ui.px(800),
        .height = ui.auto(),
        .background_color = .{ 0.1, 0.1, 0.1, 1.0 },
        .padding = 20,
        .children = &.{
            // Header
            try builder.box(.{
                .width = ui.auto(),
                .height = ui.auto(),
                .background_color = .{ 0.2, 0.3, 0.4, 1.0 },
                .padding = 15,
                .margin_bottom = 10,
                .children = &.{
                    try builder.text("Builder API Demo", .{
                        .font_size = 32,
                        .color = .{ 1.0, 1.0, 1.0, 1.0 },
                    }),
                },
            }),

            // Content cards
            try builder.box(.{
                .width = ui.auto(),
                .height = ui.auto(),
                .background_color = .{ 0.3, 0.2, 0.4, 1.0 },
                .padding = 12,
                .margin_bottom = 8,
                .children = &.{
                    try builder.text("Much cleaner than the old API!", .{
                        .font_size = 18,
                        .color = .{ 1.0, 1.0, 1.0, 1.0 },
                    }),
                },
            }),

            try builder.box(.{
                .width = ui.auto(),
                .height = ui.auto(),
                .background_color = .{ 0.2, 0.4, 0.3, 1.0 },
                .padding = 12,
                .margin_bottom = 8,
                .children = &.{
                    try builder.text("Declarative tree structure", .{
                        .font_size = 18,
                        .color = .{ 1.0, 1.0, 1.0, 1.0 },
                    }),
                },
            }),

            try builder.box(.{
                .width = ui.auto(),
                .height = ui.auto(),
                .background_color = .{ 0.4, 0.3, 0.2, 1.0 },
                .padding = 12,
                .margin_bottom = 8,
                .children = &.{
                    try builder.text("No manual appendChild needed!", .{
                        .font_size = 18,
                        .color = .{ 1.0, 1.0, 1.0, 1.0 },
                    }),
                },
            }),

            // Footer
            try builder.box(.{
                .width = ui.auto(),
                .height = ui.auto(),
                .background_color = .{ 0.15, 0.15, 0.15, 1.0 },
                .padding = 10,
                .margin_top = 20,
                .children = &.{
                    try builder.text("Builder Pattern FTW", .{
                        .font_size = 14,
                        .color = .{ 0.7, 0.7, 0.7, 1.0 },
                    }),
                },
            }),
        },
    });
    defer root.deinit();

    // Debug print tree
    std.log.info("UI Tree:", .{});
    root.debugPrint(0);

    // Create UI renderer
    const text_renderer_ptr = if (eng.text_renderer) |*tr| tr else null;
    var ui_renderer = try ui.UIRenderer.init(allocator, eng.device.logical_device, eng.pipeline.render_pass, text_renderer_ptr);
    defer ui_renderer.deinit();

    // Main loop
    while (eng.isRunning()) {
        eng.pollEvents();

        var frame = try eng.beginFrame();
        defer frame.end();

        // Render UI tree (apply DPI scaling)
        try ui_renderer.render(root, frame.command_buffer, eng.swapchain.extent.width, eng.swapchain.extent.height, eng.content_scale_x);
    }
}
