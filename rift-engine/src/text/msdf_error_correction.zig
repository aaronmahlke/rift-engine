const std = @import("std");
const ttf_parser = @import("ttf_parser.zig");
const msdf_gen = @import("msdf_gen.zig");

/// MSDF Error Correction
/// Detects and fixes artifacts in the distance field by checking for discontinuities
pub fn correctMSDFErrors(
    allocator: std.mem.Allocator,
    atlas_data: []u8,
    width: u32,
    height: u32,
    outline: ttf_parser.GlyphOutline,
    scale: f32,
    range: f32,
    threshold: f32,
) !void {
    _ = allocator;
    
    // Scan for suspicious pixels (where median differs significantly from neighbors)
    var y: u32 = 1;
    while (y < height - 1) : (y += 1) {
        var x: u32 = 1;
        while (x < width - 1) : (x += 1) {
            const idx = (y * width + x) * 3;
            
            // Get current pixel RGB
            const r = @as(f32, @floatFromInt(atlas_data[idx + 0])) / 255.0;
            const g = @as(f32, @floatFromInt(atlas_data[idx + 1])) / 255.0;
            const b = @as(f32, @floatFromInt(atlas_data[idx + 2])) / 255.0;
            
            // Calculate median
            const current_median = median3(r, g, b);
            
            // Check 4 neighbors
            const neighbors = [_]struct { dx: i32, dy: i32 }{
                .{ .dx = -1, .dy = 0 },  // left
                .{ .dx = 1, .dy = 0 },   // right
                .{ .dx = 0, .dy = -1 },  // top
                .{ .dx = 0, .dy = 1 },   // bottom
            };
            
            var neighbor_median_sum: f32 = 0.0;
            var neighbor_count: u32 = 0;
            
            for (neighbors) |n| {
                const nx = @as(i32, @intCast(x)) + n.dx;
                const ny = @as(i32, @intCast(y)) + n.dy;
                
                if (nx >= 0 and nx < width and ny >= 0 and ny < height) {
                    const nidx = (@as(u32, @intCast(ny)) * width + @as(u32, @intCast(nx))) * 3;
                    const nr = @as(f32, @floatFromInt(atlas_data[nidx + 0])) / 255.0;
                    const ng = @as(f32, @floatFromInt(atlas_data[nidx + 1])) / 255.0;
                    const nb = @as(f32, @floatFromInt(atlas_data[nidx + 2])) / 255.0;
                    neighbor_median_sum += median3(nr, ng, nb);
                    neighbor_count += 1;
                }
            }
            
            if (neighbor_count == 0) continue;
            
            const neighbor_median_avg = neighbor_median_sum / @as(f32, @floatFromInt(neighbor_count));
            const deviation = @abs(current_median - neighbor_median_avg);
            
            // If deviation is significant, this pixel might be wrong
            if (deviation > threshold) {
                // Re-compute exact distance at this pixel
                const px = @as(f32, @floatFromInt(x)) + 0.5;
                const py = @as(f32, @floatFromInt(y)) + 0.5;
                
                // Use a dummy generator just for the calculation
                var generator = msdf_gen.MSDFGenerator.init(width, height, range);
                const corrected = try generator.calculateMSDFAtPoint(outline, px, py, scale);
                
                // Apply correction
                atlas_data[idx + 0] = @intFromFloat(@max(0, @min(255, corrected.r * 255.0)));
                atlas_data[idx + 1] = @intFromFloat(@max(0, @min(255, corrected.g * 255.0)));
                atlas_data[idx + 2] = @intFromFloat(@max(0, @min(255, corrected.b * 255.0)));
            }
        }
    }
}

/// Calculate median of 3 values
fn median3(a: f32, b: f32, c: f32) f32 {
    return @max(@min(a, b), @min(@max(a, b), c));
}

