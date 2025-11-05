const std = @import("std");
const engine = @import("rift-engine");
const ui = engine.ui;

// Context for render callback
const RenderContext = struct {
    allocator: std.mem.Allocator,
    ui_renderer: *ui.UIRenderer,
    id_gen: *ui.ElementIdGenerator,
};

// Render callback for realtime resize
fn renderUI(eng: *engine.Engine) !void {
    // Get context from engine userdata
    const ctx_ptr = @as(?*RenderContext, @ptrCast(@alignCast(eng.render_callback_userdata)));
    if (ctx_ptr) |ctx| {
        var frame = try eng.beginFrame();
        defer frame.end();

        // Rebuild UI tree
        var builder = ui.Builder.init(ctx.allocator, ctx.id_gen);
        const root = try buildUITree(&builder);
        defer root.deinit();

        // Render UI
        try ctx.ui_renderer.render(root, frame.command_buffer, eng.swapchain.extent.width, eng.swapchain.extent.height);
    }
}

// Build UI tree (extracted so it can be reused)
fn buildUITree(builder: *ui.Builder) !*ui.Element {
    return try builder.box(.{
        .width = ui.auto(),
        .height = ui.auto(),
        .background_color = .{ 0.05, 0.05, 0.05, 1.0 },
        .padding = 20,
        .flex_direction = .column,
        .gap = 15,
        .children = &.{
            // Header with horizontal layout
            try builder.box(.{
                .width = ui.auto(),
                .height = ui.auto(),
                .background_color = .{ 0.15, 0.15, 0.2, 1.0 },
                .padding = 15,
                .flex_direction = .row,
                .justify_content = .space_between,
                .align_items = .center,
                .children = &.{
                    try builder.text("Flexbox Demo", .{
                        .font_size = 32,
                        .color = .{ 1.0, 1.0, 1.0, 1.0 },
                    }),
                    try builder.text("Powered by Rift", .{
                        .font_size = 16,
                        .color = .{ 0.7, 0.7, 0.7, 1.0 },
                    }),
                },
            }),

            // Row of cards with space-between
            try builder.box(.{
                .width = ui.auto(),
                .height = ui.auto(),
                .flex_direction = .row,
                .justify_content = .space_between,
                .gap = 10,
                .padding = 10,
                .children = &.{
                    try builder.box(.{
                        .width = ui.percent(0.5),
                        .background_color = .{ 0.3, 0.2, 0.4, 1.0 },
                        .padding = 15,
                        .children = &.{
                            try builder.text("Card 1", .{
                                .font_size = 20,
                                .color = .{ 1.0, 1.0, 1.0, 1.0 },
                            }),
                        },
                    }),
                    try builder.box(.{
                        .flex_grow = 1,
                        .background_color = .{ 0.2, 0.4, 0.3, 1.0 },
                        .padding = 15,
                        .children = &.{
                            try builder.text("Card 2", .{
                                .font_size = 20,
                                .color = .{ 1.0, 1.0, 1.0, 1.0 },
                            }),
                        },
                    }),
                    try builder.box(.{
                        .flex_grow = 1,
                        .background_color = .{ 0.4, 0.3, 0.2, 1.0 },
                        .padding = 15,
                        .children = &.{
                            try builder.text("Card 3", .{
                                .font_size = 20,
                                .color = .{ 1.0, 1.0, 1.0, 1.0 },
                            }),
                        },
                    }),
                },
            }),

            // Centered content
            try builder.box(.{
                .width = ui.auto(),
                .height = ui.px(150),
                .background_color = .{ 0.2, 0.2, 0.25, 1.0 },
                .flex_direction = .row,
                .justify_content = .center,
                .align_items = .center,
                .children = &.{
                    try builder.box(.{
                        .background_color = .{ 0.8, 0.2, 0.2, 1.0 },
                        .padding = 20,
                        .children = &.{
                            try builder.text("Centered!", .{
                                .font_size = 24,
                                .color = .{ 1.0, 1.0, 1.0, 1.0 },
                            }),
                        },
                    }),
                },
            }),

            // Footer with flex-end justify
            try builder.box(.{
                .width = ui.auto(),
                .height = ui.auto(),
                .background_color = .{ 0.1, 0.1, 0.1, 1.0 },
                .padding = 10,
                .flex_direction = .row,
                .justify_content = .flex_end,
                .gap = 10,
                .children = &.{
                    try builder.text("Action 1", .{
                        .font_size = 14,
                        .color = .{ 0.7, 0.7, 0.7, 1.0 },
                    }),
                    try builder.text("Action 2", .{
                        .font_size = 14,
                        .color = .{ 0.7, 0.7, 0.7, 1.0 },
                    }),
                    try builder.text("Action 3", .{
                        .font_size = 14,
                        .color = .{ 0.7, 0.7, 0.7, 1.0 },
                    }),
                },
            }),
        },
    });
}

pub fn main() !void {
    var gpa = std.heap.GeneralPurposeAllocator(.{}){};
    defer _ = gpa.deinit();
    const allocator = gpa.allocator();

    // Initialize engine
    const eng = try engine.Engine.init(allocator, .{
        .window_width = 1280,
        .window_height = 720,
        .window_title = "Flexbox Demo",
        .enable_validation = true,
    });
    defer eng.deinit();

    std.log.info("Flexbox Demo - powerful layout engine", .{});

    // Create ID generator and builder
    var id_gen = ui.ElementIdGenerator.init();
    var builder = ui.Builder.init(allocator, &id_gen);

    // Build initial UI tree
    const root = try buildUITree(&builder);
    defer root.deinit();

    // Debug print tree
    std.log.info("UI Tree:", .{});
    root.debugPrint(0);

    // Create UI renderer
    const text_renderer_ptr = if (eng.text_renderer) |*tr| tr else null;
    var ui_renderer = try ui.UIRenderer.init(allocator, eng.device.logical_device, eng.pipeline.render_pass, text_renderer_ptr);
    defer ui_renderer.deinit();

    // Set up render context for resize callback
    var render_context = RenderContext{
        .allocator = allocator,
        .ui_renderer = &ui_renderer,
        .id_gen = &id_gen,
    };
    eng.render_callback_userdata = &render_context;
    eng.setRenderCallback(renderUI);

    // Main loop
    while (eng.isRunning()) {
        eng.pollEvents();

        var frame = try eng.beginFrame();
        defer frame.end();

        // Render UI tree with Flexbox layout
        try ui_renderer.render(root, frame.command_buffer, eng.swapchain.extent.width, eng.swapchain.extent.height);
    }
}
