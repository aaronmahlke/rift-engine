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
        .window_title = "Block Layout Test",
        .enable_validation = true,
    });
    defer eng.deinit();

    std.log.info("Block Layout Test - auto-sizing and vertical stacking", .{});

    var id_gen = ui.ElementIdGenerator.init();

    // Root container - full width, auto height
    var root_style = ui.Style.init();
    root_style.width = .{ .px = 800 };
    root_style.height = .auto;
    root_style.background_color = .{ 0.1, 0.1, 0.1, 1.0 };
    root_style.padding(40);

    const root = try ui.Element.init(allocator, id_gen.generate(), root_style);
    defer root.deinit();

    // Header - auto-sized to content
    var header_style = ui.Style.init();
    header_style.width = .auto;
    header_style.height = .auto;
    header_style.background_color = .{ 0.2, 0.3, 0.4, 1.0 };
    header_style.padding(15);
    header_style.margin_bottom = 10;

    const header = try ui.Element.init(allocator, id_gen.generate(), header_style);
    try root.appendChild(header);

    var header_text_style = ui.Style.init();
    header_text_style.font_size = 32;
    header_text_style.text_color = .{ 1.0, 1.0, 1.0, 1.0 };
    const header_text = try ui.Element.initText(allocator, id_gen.generate(), header_text_style, "Block Layout Demo");
    try header.appendChild(header_text);

    // Content cards - each auto-sized
    const card_colors = [_][4]f32{
        .{ 0.3, 0.2, 0.4, 1.0 },
        .{ 0.2, 0.4, 0.3, 1.0 },
        .{ 0.4, 0.3, 0.2, 1.0 },
    };

    const card_texts = [_][]const u8{
        "This box auto-sizes to fit its text content",
        "Margins and padding are automatically applied",
        "Each box stacks vertically in block layout",
    };

    for (card_colors, card_texts) |color, text| {
        var card_style = ui.Style.init();
        card_style.width = .auto;
        card_style.height = .auto;
        card_style.background_color = color;
        card_style.padding(12);
        card_style.margin_bottom = 8;

        const card = try ui.Element.init(allocator, id_gen.generate(), card_style);
        try root.appendChild(card);

        var card_text_style = ui.Style.init();
        card_text_style.font_size = 18;
        card_text_style.text_color = .{ 1.0, 1.0, 1.0, 1.0 };
        const card_text = try ui.Element.initText(allocator, id_gen.generate(), card_text_style, text);
        try card.appendChild(card_text);
    }

    // Footer with smaller text
    var footer_style = ui.Style.init();
    footer_style.width = .auto;
    footer_style.height = .auto;
    footer_style.background_color = .{ 0.15, 0.15, 0.15, 1.0 };
    footer_style.padding(10);
    footer_style.margin_top = 20;

    const footer = try ui.Element.init(allocator, id_gen.generate(), footer_style);
    try root.appendChild(footer);

    var footer_text_style = ui.Style.init();
    footer_text_style.font_size = 14;
    footer_text_style.text_color = .{ 0.7, 0.7, 0.7, 1.0 };
    const footer_text = try ui.Element.initText(allocator, id_gen.generate(), footer_text_style, "Phase 2: Box Model + Block Layout");
    try footer.appendChild(footer_text);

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

        // Render UI tree - block layout automatically stacks and sizes elements (apply DPI scaling)
        try ui_renderer.render(root, frame.command_buffer, eng.swapchain.extent.width, eng.swapchain.extent.height, eng.content_scale_x);
    }
}
