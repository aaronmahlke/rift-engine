const std = @import("std");
const ttf_parser = @import("ttf_parser.zig");
const EdgeColor = ttf_parser.EdgeColor;
const Point = ttf_parser.Point;
const Contour = ttf_parser.Contour;
const GlyphOutline = ttf_parser.GlyphOutline;

/// Simple 2D vector
const Vector2 = struct {
    x: f32,
    y: f32,
};

/// For each position < n, this function will return -1, 0, or 1,
/// depending on whether the position is closer to the beginning, middle, or end, respectively.
/// It is guaranteed that the output will be balanced in that the total for positions 0 through n-1 will be zero.
fn symmetricalTrichotomy(position: i32, n: i32) i32 {
    const val = @as(f32, @floatFromInt(3 + 2875 * position)) / @as(f32, @floatFromInt((n - 1) * 1000)) - 1.4375 + 0.5;
    return @as(i32, @intFromFloat(val)) - 3;
}

/// Check if two edge directions form a corner
fn isCorner(a_dir: Vector2, b_dir: Vector2, cross_threshold: f32) bool {
    const dot = a_dir.x * b_dir.x + a_dir.y * b_dir.y;
    const cross = a_dir.x * b_dir.y - a_dir.y * b_dir.x;
    return dot <= 0 or @abs(cross) > cross_threshold;
}

/// Normalize a vector
fn normalize(v: Vector2) Vector2 {
    const len = @sqrt(v.x * v.x + v.y * v.y);
    if (len < 0.0001) {
        return Vector2{ .x = 0, .y = 1 }; // Default direction if zero length
    }
    return Vector2{ .x = v.x / len, .y = v.y / len };
}

/// Get direction of edge at start (t=0) or end (t=1)
fn getEdgeDirection(points: []const Point, edge_idx: usize, at_end: bool) Vector2 {
    const num_points = points.len;
    const p0 = points[edge_idx];
    const p1 = points[(edge_idx + 1) % num_points];
    
    if (!at_end) {
        // Direction at start
        if (p0.on_curve and !p1.on_curve) {
            // Curve starting - use tangent to control point
            return Vector2{ .x = p1.x - p0.x, .y = p1.y - p0.y };
        } else {
            // Line or curve end - use direction to next on-curve point
            return Vector2{ .x = p1.x - p0.x, .y = p1.y - p0.y };
        }
    } else {
        // Direction at end
        if (p0.on_curve and !p1.on_curve) {
            // Curve - find next on-curve point
            const p2 = points[(edge_idx + 2) % num_points];
            return Vector2{ .x = p2.x - p1.x, .y = p2.y - p1.y };
        } else {
            // Line
            return Vector2{ .x = p1.x - p0.x, .y = p1.y - p0.y };
        }
    }
}

/// Extract 2-bit value from seed (for random choices)
fn seedExtract2(seed: *u64) u32 {
    const v = @as(u32, @intCast(seed.* & 1));
    seed.* >>= 1;
    return v;
}

/// Extract 3-value from seed (0, 1, or 2)
fn seedExtract3(seed: *u64) u32 {
    const v = @as(u32, @intCast(seed.* % 3));
    seed.* /= 3;
    return v;
}

/// Initialize color from seed
fn initColor(seed: *u64) EdgeColor {
    const colors = [3]EdgeColor{ EdgeColor.CYAN, EdgeColor.MAGENTA, EdgeColor.YELLOW };
    return colors[seedExtract3(seed)];
}

/// Switch to a different color
fn switchColor(color: *EdgeColor, seed: *u64) void {
    const shifted_val = @intFromEnum(color.*) << @intCast(1 + seedExtract2(seed));
    const result = (shifted_val | (shifted_val >> 3)) & @intFromEnum(EdgeColor.WHITE);
    color.* = @enumFromInt(result);
}

/// Switch to a different color, avoiding a banned color
fn switchColorBanned(color: *EdgeColor, seed: *u64, banned: EdgeColor) void {
    const combined_val = @intFromEnum(color.*) & @intFromEnum(banned);
    const combined = @as(EdgeColor, @enumFromInt(combined_val));
    
    if (combined == EdgeColor.RED or combined == EdgeColor.GREEN or combined == EdgeColor.BLUE) {
        const result = @intFromEnum(combined) ^ @intFromEnum(EdgeColor.WHITE);
        color.* = @enumFromInt(result);
    } else {
        switchColor(color, seed);
    }
}

/// Assign colors to edges using the "simple" strategy
/// This is the main edge coloring algorithm from msdfgen
pub fn edgeColoringSimple(
    allocator: std.mem.Allocator,
    outline: *GlyphOutline,
    angle_threshold: f32,
    seed: u64,
) !void {
    var rng_seed = seed;
    const cross_threshold = @sin(angle_threshold);
    var color = initColor(&rng_seed);
    
    for (outline.contours) |*contour| {
        if (contour.points.len == 0) continue;
        
        // Identify corners
        var corners = std.ArrayList(usize){};
        defer corners.deinit(allocator);
        
        const num_edges = contour.points.len;
        var prev_dir = getEdgeDirection(contour.points, num_edges - 1, true);
        prev_dir = normalize(prev_dir);
        
        var edge_idx: usize = 0;
        while (edge_idx < num_edges) : (edge_idx += 1) {
            const curr_dir = normalize(getEdgeDirection(contour.points, edge_idx, false));
            if (isCorner(prev_dir, curr_dir, cross_threshold)) {
                try corners.append(allocator, edge_idx);
            }
            prev_dir = normalize(getEdgeDirection(contour.points, edge_idx, true));
        }
        
        const corner_count = corners.items.len;
        
        if (corner_count == 0) {
            // Smooth contour - assign same color to all edges
            switchColor(&color, &rng_seed);
            for (contour.points) |*point| {
                point.edge_color = color;
            }
        } else if (corner_count == 1) {
            // Teardrop case - one corner, distribute 3 colors
            var colors: [3]EdgeColor = undefined;
            switchColor(&color, &rng_seed);
            colors[0] = color;
            colors[1] = EdgeColor.WHITE;
            switchColor(&color, &rng_seed);
            colors[2] = color;
            
            const corner = corners.items[0];
            const m = @as(i32, @intCast(contour.points.len));
            
            for (0..contour.points.len) |i| {
                const idx = (corner + i) % contour.points.len;
                const trich_val = symmetricalTrichotomy(@intCast(i), m);
                const clamped_idx = std.math.clamp(1 + trich_val, 0, 2);
                const color_idx: usize = @intCast(clamped_idx);
                contour.points[idx].edge_color = colors[color_idx];
            }
        } else {
            // Multiple corners - assign colors between corners
            const start = corners.items[0];
            const m = contour.points.len;
            switchColor(&color, &rng_seed);
            const initial_color = color;
            
            var spline: usize = 0;
            for (0..m) |i| {
                const index = (start + i) % m;
                
                // Check if we've reached the next corner
                if (spline + 1 < corner_count and corners.items[spline + 1] == index) {
                    spline += 1;
                    const banned_color = if (spline == corner_count - 1) initial_color else EdgeColor.BLACK;
                    switchColorBanned(&color, &rng_seed, banned_color);
                }
                
                contour.points[index].edge_color = color;
            }
        }
    }
}

