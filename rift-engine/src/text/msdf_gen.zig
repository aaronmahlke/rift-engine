const std = @import("std");
const ttf_parser = @import("ttf_parser.zig");

/// MSDF generation for a single glyph
pub const MSDFGenerator = struct {
    width: u32,
    height: u32,
    range: f32,  // Distance range in pixels
    
    pub fn init(width: u32, height: u32, range: f32) MSDFGenerator {
        return .{
            .width = width,
            .height = height,
            .range = range,
        };
    }
    
    /// Generate MSDF bitmap for a glyph outline
    /// Returns RGB data where each channel represents pseudo-distance from a different edge
    pub fn generateMSDF(
        self: *MSDFGenerator,
        allocator: std.mem.Allocator,
        outline: ttf_parser.GlyphOutline,
        scale: f32,
    ) ![]u8 {
        // Allocate output buffer (3 channels: RGB)
        const pixel_count = self.width * self.height;
        const output = try allocator.alloc(u8, pixel_count * 3);
        
        // Process each pixel
        var y: u32 = 0;
        while (y < self.height) : (y += 1) {
            var x: u32 = 0;
            while (x < self.width) : (x += 1) {
                const px = @as(f32, @floatFromInt(x)) + 0.5;
                const py = @as(f32, @floatFromInt(y)) + 0.5;
                
                // Calculate MSDF value at this pixel
                const msdf = try self.calculateMSDFAtPoint(outline, px, py, scale);
                
                // Store in output buffer
                const idx = (y * self.width + x) * 3;
                output[idx + 0] = @intFromFloat(@max(0, @min(255, msdf.r * 255.0)));
                output[idx + 1] = @intFromFloat(@max(0, @min(255, msdf.g * 255.0)));
                output[idx + 2] = @intFromFloat(@max(0, @min(255, msdf.b * 255.0)));
            }
        }
        
        return output;
    }
    
    /// MSDF value (3 channels)
    const MSDFValue = struct {
        r: f32,
        g: f32,
        b: f32,
    };
    
    /// Calculate MSDF value at a specific point
    fn calculateMSDFAtPoint(
        self: *MSDFGenerator,
        outline: ttf_parser.GlyphOutline,
        px: f32,
        py: f32,
        scale: f32,
    ) !MSDFValue {
        
        // For each contour, find the closest edge
        var min_dist_r: f32 = std.math.floatMax(f32);
        var min_dist_g: f32 = std.math.floatMax(f32);
        var min_dist_b: f32 = std.math.floatMax(f32);
        
        for (outline.contours) |contour| {
            if (contour.points.len == 0) continue;
            
            // Iterate through edges in the contour
            var i: usize = 0;
            while (i < contour.points.len) : (i += 1) {
                const p0 = contour.points[i];
                const p1 = contour.points[(i + 1) % contour.points.len];
                
                // Check if this is a line or a quadratic Bezier curve
                const is_curve = !p1.on_curve and i + 1 < contour.points.len;
                
                if (is_curve) {
                    // Quadratic Bezier: p0 (on) -> p1 (control) -> p2 (on)
                    const p2 = contour.points[(i + 2) % contour.points.len];
                    const dist = distanceToQuadraticBezier(
                        px, py,
                        p0.x * scale, p0.y * scale,
                        p1.x * scale, p1.y * scale,
                        p2.x * scale, p2.y * scale,
                    );
                    
                    // Assign to different channels based on edge angle
                    // This is a simplified approach - real MSDF uses edge coloring
                    const angle = std.math.atan2(p2.y - p0.y, p2.x - p0.x);
                    if (angle < -2.0944 or angle > 2.0944) { // ~120 degrees
                        min_dist_r = @min(min_dist_r, dist);
                    } else if (angle < 0) {
                        min_dist_g = @min(min_dist_g, dist);
                    } else {
                        min_dist_b = @min(min_dist_b, dist);
                    }
                    
                    i += 1; // Skip the control point
                } else {
                    // Straight line
                    const dist = distanceToLine(
                        px, py,
                        p0.x * scale, p0.y * scale,
                        p1.x * scale, p1.y * scale,
                    );
                    
                    // Assign to different channels
                    const angle = std.math.atan2(p1.y - p0.y, p1.x - p0.x);
                    if (angle < -2.0944 or angle > 2.0944) {
                        min_dist_r = @min(min_dist_r, dist);
                    } else if (angle < 0) {
                        min_dist_g = @min(min_dist_g, dist);
                    } else {
                        min_dist_b = @min(min_dist_b, dist);
                    }
                }
            }
        }
        
        // Determine if point is inside or outside the shape
        const inside = isPointInside(outline, px, py, scale);
        const sign: f32 = if (inside) 1.0 else -1.0;
        
        // Normalize distances to [0, 1] range
        const range = self.range;
        return MSDFValue{
            .r = 0.5 + sign * @min(min_dist_r, range) / (2.0 * range),
            .g = 0.5 + sign * @min(min_dist_g, range) / (2.0 * range),
            .b = 0.5 + sign * @min(min_dist_b, range) / (2.0 * range),
        };
    }
};

/// Calculate distance from point to line segment
fn distanceToLine(px: f32, py: f32, x0: f32, y0: f32, x1: f32, y1: f32) f32 {
    const dx = x1 - x0;
    const dy = y1 - y0;
    const len_sq = dx * dx + dy * dy;
    
    if (len_sq < 0.001) {
        // Degenerate line (point)
        const dpx = px - x0;
        const dpy = py - y0;
        return @sqrt(dpx * dpx + dpy * dpy);
    }
    
    // Project point onto line
    const t = @max(0.0, @min(1.0, ((px - x0) * dx + (py - y0) * dy) / len_sq));
    const proj_x = x0 + t * dx;
    const proj_y = y0 + t * dy;
    
    const dpx = px - proj_x;
    const dpy = py - proj_y;
    return @sqrt(dpx * dpx + dpy * dpy);
}

/// Calculate distance from point to quadratic Bezier curve
fn distanceToQuadraticBezier(
    px: f32, py: f32,
    x0: f32, y0: f32,
    x1: f32, y1: f32,
    x2: f32, y2: f32,
) f32 {
    // Sample the curve and find minimum distance
    // For better accuracy, we could solve the cubic equation, but sampling is simpler
    const samples = 16;
    var min_dist: f32 = std.math.floatMax(f32);
    
    var i: u32 = 0;
    while (i <= samples) : (i += 1) {
        const t = @as(f32, @floatFromInt(i)) / @as(f32, @floatFromInt(samples));
        
        // Quadratic Bezier formula: B(t) = (1-t)^2*P0 + 2*(1-t)*t*P1 + t^2*P2
        const t_inv = 1.0 - t;
        const bx = t_inv * t_inv * x0 + 2.0 * t_inv * t * x1 + t * t * x2;
        const by = t_inv * t_inv * y0 + 2.0 * t_inv * t * y1 + t * t * y2;
        
        const dx = px - bx;
        const dy = py - by;
        const dist = @sqrt(dx * dx + dy * dy);
        min_dist = @min(min_dist, dist);
    }
    
    return min_dist;
}

/// Check if a point is inside the glyph outline using ray casting
pub fn isPointInside(outline: ttf_parser.GlyphOutline, px: f32, py: f32, scale: f32) bool {
    var crossings: i32 = 0;
    
    for (outline.contours) |contour| {
        if (contour.points.len == 0) continue;
        
        var i: usize = 0;
        while (i < contour.points.len) {
            const p0 = contour.points[i];
            const next_i = (i + 1) % contour.points.len;
            const p1 = contour.points[next_i];
            
            // Handle both line segments and curves
            // For simplicity, we'll just use the on-curve points for ray casting
            // This is approximate but works well enough
            
            if (p0.on_curve and p1.on_curve) {
                // Simple line segment
                const y0 = p0.y * scale;
                const y1 = p1.y * scale;
                
                // Check if horizontal ray from (px, py) crosses this edge
                if ((y0 <= py and y1 > py) or (y1 <= py and y0 > py)) {
                    const x0 = p0.x * scale;
                    const x1 = p1.x * scale;
                    
                    // Calculate x coordinate of intersection
                    const t = (py - y0) / (y1 - y0);
                    const x_intersect = x0 + t * (x1 - x0);
                    
                    if (x_intersect > px) {
                        crossings += 1;
                    }
                }
                i += 1;
            } else if (p0.on_curve and !p1.on_curve) {
                // Quadratic curve: need to find the next on-curve point
                const next_next_i = (i + 2) % contour.points.len;
                const p2 = contour.points[next_next_i];
                
                // Sample the curve and count crossings
                const samples = 8;
                var j: u32 = 0;
                while (j < samples) : (j += 1) {
                    const t0 = @as(f32, @floatFromInt(j)) / @as(f32, @floatFromInt(samples));
                    const t1 = @as(f32, @floatFromInt(j + 1)) / @as(f32, @floatFromInt(samples));
                    
                    const t0_inv = 1.0 - t0;
                    const y0 = (t0_inv * t0_inv * p0.y + 2.0 * t0_inv * t0 * p1.y + t0 * t0 * p2.y) * scale;
                    
                    const t1_inv = 1.0 - t1;
                    const y1 = (t1_inv * t1_inv * p0.y + 2.0 * t1_inv * t1 * p1.y + t1 * t1 * p2.y) * scale;
                    
                    if ((y0 <= py and y1 > py) or (y1 <= py and y0 > py)) {
                        const x0 = (t0_inv * t0_inv * p0.x + 2.0 * t0_inv * t0 * p1.x + t0 * t0 * p2.x) * scale;
                        const x1 = (t1_inv * t1_inv * p0.x + 2.0 * t1_inv * t1 * p1.x + t1 * t1 * p2.x) * scale;
                        
                        const t = (py - y0) / (y1 - y0);
                        const x_intersect = x0 + t * (x1 - x0);
                        
                        if (x_intersect > px) {
                            crossings += 1;
                        }
                    }
                }
                
                i += 2; // Skip control point
            } else {
                // Shouldn't happen in well-formed fonts
                i += 1;
            }
        }
    }
    
    // Odd number of crossings means inside
    return (@mod(crossings, 2)) == 1;
}

