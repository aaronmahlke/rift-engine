const std = @import("std");
const atlas_packer = @import("atlas_packer.zig");

test "Atlas packer - basic packing" {
    const allocator = std.testing.allocator;
    
    var packer = atlas_packer.AtlasPacker.init(allocator, 256, 256);
    defer packer.deinit();
    
    std.debug.print("\nTesting basic atlas packing (256x256):\n", .{});
    
    // Pack some rectangles
    const rect1 = try packer.pack(64, 64);
    try std.testing.expect(rect1 != null);
    std.debug.print("  Rect 1 (64x64): ({}, {}) at shelf {}\n", .{rect1.?.x, rect1.?.y, 0});
    
    const rect2 = try packer.pack(32, 64);
    try std.testing.expect(rect2 != null);
    std.debug.print("  Rect 2 (32x64): ({}, {}) - should be on same shelf\n", .{rect2.?.x, rect2.?.y});
    
    const rect3 = try packer.pack(128, 32);
    try std.testing.expect(rect3 != null);
    std.debug.print("  Rect 3 (128x32): ({}, {})\n", .{rect3.?.x, rect3.?.y});
    
    // Now pack something that needs a new shelf
    const rect4 = try packer.pack(128, 128);
    try std.testing.expect(rect4 != null);
    std.debug.print("  Rect 4 (128x128): ({}, {}) - should be on new shelf\n", .{rect4.?.x, rect4.?.y});
    
    // Verify positions
    try std.testing.expectEqual(@as(u32, 0), rect1.?.x);
    try std.testing.expectEqual(@as(u32, 0), rect1.?.y);
    
    try std.testing.expectEqual(@as(u32, 64), rect2.?.x);  // Should be right after rect1
    try std.testing.expectEqual(@as(u32, 0), rect2.?.y);   // Same shelf
    
    // rect3 also fits on first shelf since it's shorter than the shelf height
    try std.testing.expectEqual(@as(u32, 0), rect3.?.y);   // Same shelf
    
    try std.testing.expectEqual(@as(u32, 0), rect4.?.x);   // New shelf starts at x=0
    try std.testing.expectEqual(@as(u32, 64), rect4.?.y);  // Should be below first shelf
}

test "Atlas packer - overflow handling" {
    const allocator = std.testing.allocator;
    
    var packer = atlas_packer.AtlasPacker.init(allocator, 64, 64);
    defer packer.deinit();
    
    std.debug.print("\nTesting overflow (64x64 atlas):\n", .{});
    
    // Pack rectangles that fit
    const rect1 = try packer.pack(32, 32);
    try std.testing.expect(rect1 != null);
    std.debug.print("  Rect 1 (32x32): OK at ({}, {})\n", .{rect1.?.x, rect1.?.y});
    
    const rect2 = try packer.pack(32, 32);
    try std.testing.expect(rect2 != null);
    std.debug.print("  Rect 2 (32x32): OK at ({}, {})\n", .{rect2.?.x, rect2.?.y});
    
    const rect3 = try packer.pack(64, 32);
    try std.testing.expect(rect3 != null);
    std.debug.print("  Rect 3 (64x32): OK at ({}, {})\n", .{rect3.?.x, rect3.?.y});
    
    // This one should fail - no more room
    const rect4 = try packer.pack(64, 32);
    try std.testing.expect(rect4 == null);
    std.debug.print("  Rect 4 (64x32): Failed as expected (no room)\n", .{});
    
    // Try something too large for the atlas
    const rect5 = try packer.pack(128, 128);
    try std.testing.expect(rect5 == null);
    std.debug.print("  Rect 5 (128x128): Failed as expected (too large)\n", .{});
}

test "Atlas packer - reset" {
    const allocator = std.testing.allocator;
    
    var packer = atlas_packer.AtlasPacker.init(allocator, 128, 128);
    defer packer.deinit();
    
    std.debug.print("\nTesting reset:\n", .{});
    
    // Pack some rectangles
    _ = try packer.pack(64, 64);
    _ = try packer.pack(64, 64);
    std.debug.print("  Packed 2 rectangles\n", .{});
    
    // Reset
    packer.reset();
    std.debug.print("  Reset packer\n", .{});
    
    // Should be able to pack from the beginning again
    const rect1 = try packer.pack(64, 64);
    try std.testing.expect(rect1 != null);
    try std.testing.expectEqual(@as(u32, 0), rect1.?.x);
    try std.testing.expectEqual(@as(u32, 0), rect1.?.y);
    std.debug.print("  First rect after reset at (0, 0) as expected\n", .{});
}

test "Atlas packer - many small items" {
    const allocator = std.testing.allocator;
    
    var packer = atlas_packer.AtlasPacker.init(allocator, 512, 512);
    defer packer.deinit();
    
    std.debug.print("\nTesting many small items (512x512 atlas):\n", .{});
    
    // Pack lots of small rectangles
    const item_size = 16;
    var count: u32 = 0;
    
    while (count < 1000) : (count += 1) {
        const rect = try packer.pack(item_size, item_size);
        if (rect == null) break;
    }
    
    std.debug.print("  Packed {} items of size {}x{}\n", .{count, item_size, item_size});
    
    // Calculate expected capacity
    const items_per_row = 512 / item_size;
    const rows = 512 / item_size;
    const expected_capacity = items_per_row * rows;
    
    std.debug.print("  Expected capacity: {}\n", .{expected_capacity});
    
    // Should be able to pack at least most of the expected capacity
    // (Some may be lost to shelf fragmentation)
    try std.testing.expect(count >= expected_capacity * 95 / 100);
}

test "Atlas packer - varying sizes" {
    const allocator = std.testing.allocator;
    
    var packer = atlas_packer.AtlasPacker.init(allocator, 256, 256);
    defer packer.deinit();
    
    std.debug.print("\nTesting varying sizes:\n", .{});
    
    const sizes = [_]u32{ 64, 32, 48, 24, 16, 16, 32, 64 };
    
    var total_area: u32 = 0;
    for (sizes) |size| {
        const rect = try packer.pack(size, size);
        if (rect) |r| {
            std.debug.print("  {}x{} at ({}, {})\n", .{r.width, r.height, r.x, r.y});
            total_area += r.width * r.height;
        } else {
            std.debug.print("  {}x{} FAILED\n", .{size, size});
        }
    }
    
    std.debug.print("  Total packed area: {} / {} ({}%)\n", .{
        total_area,
        256 * 256,
        total_area * 100 / (256 * 256)
    });
}

