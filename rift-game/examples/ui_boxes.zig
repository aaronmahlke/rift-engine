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
        .window_title = "UI Boxes Test",
        .enable_validation = true,
    });
    defer eng.deinit();

    std.log.info("UI Boxes Test - testing element tree and rendering", .{});

    // Create UI element tree
    var id_gen = ui.ElementIdGenerator.init();

    // Root: Large gray box
    const root = try ui.Element.init(
        allocator,
        id_gen.generate(),
        ui.Style.create(800, 600, .{ 0.2, 0.2, 0.2, 1.0 }, 50, 50),
    );
    defer root.deinit();

    // Child 1: Red box
    const red_box = try ui.Element.init(
        allocator,
        id_gen.generate(),
        ui.Style.create(200, 150, .{ 0.8, 0.2, 0.2, 1.0 }, 100, 100),
    );
    try root.appendChild(red_box);

    // Child 2: Green box
    const green_box = try ui.Element.init(
        allocator,
        id_gen.generate(),
        ui.Style.create(180, 180, .{ 0.2, 0.8, 0.2, 1.0 }, 350, 120),
    );
    try root.appendChild(green_box);

    // Child 3: Blue box
    const blue_box = try ui.Element.init(
        allocator,
        id_gen.generate(),
        ui.Style.create(250, 100, .{ 0.2, 0.2, 0.8, 1.0 }, 150, 350),
    );
    try root.appendChild(blue_box);

    // Nested child: Yellow box inside red box
    const yellow_box = try ui.Element.init(
        allocator,
        id_gen.generate(),
        ui.Style.create(100, 80, .{ 0.9, 0.9, 0.2, 1.0 }, 150, 150),
    );
    try red_box.appendChild(yellow_box);

    // Add text elements to the tree
    var text_style = ui.Style.init();
    text_style.x = 60;
    text_style.y = 60;
    text_style.font_size = 28;
    text_style.text_color = .{ 1.0, 1.0, 1.0, 1.0 };
    const root_label = try ui.Element.initText(allocator, id_gen.generate(), text_style, "Root Container");
    try root.appendChild(root_label);

    text_style.x = 110;
    text_style.y = 110;
    text_style.font_size = 24;
    const red_label = try ui.Element.initText(allocator, id_gen.generate(), text_style, "Red Box");
    try red_box.appendChild(red_label);

    text_style.x = 360;
    text_style.y = 130;
    const green_label = try ui.Element.initText(allocator, id_gen.generate(), text_style, "Green");
    try green_box.appendChild(green_label);

    text_style.x = 160;
    text_style.y = 360;
    const blue_label = try ui.Element.initText(allocator, id_gen.generate(), text_style, "Blue Box");
    try blue_box.appendChild(blue_label);

    text_style.x = 160;
    text_style.y = 160;
    text_style.font_size = 20;
    text_style.text_color = .{ 0.0, 0.0, 0.0, 1.0 };
    const yellow_label = try ui.Element.initText(allocator, id_gen.generate(), text_style, "Nested!");
    try yellow_box.appendChild(yellow_label);

    // Debug print tree
    std.log.info("UI Tree:", .{});
    root.debugPrint(0);

    // Create UI renderer (with text renderer for text elements)
    const text_renderer_ptr = if (eng.text_renderer) |*tr| tr else null;
    var ui_renderer = try ui.UIRenderer.init(allocator, eng.device.logical_device, eng.pipeline.render_pass, text_renderer_ptr);
    defer ui_renderer.deinit();

    // Main loop
    while (eng.isRunning()) {
        eng.pollEvents();

        var frame = try eng.beginFrame();
        defer frame.end();

        // Render UI tree (both rectangles and text elements, apply DPI scaling)
        try ui_renderer.render(root, frame.command_buffer, eng.swapchain.extent.width, eng.swapchain.extent.height, eng.content_scale_x);
    }
}
