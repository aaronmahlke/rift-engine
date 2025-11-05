const std = @import("std");
const ttf_parser = @import("ttf_parser.zig");

/// Calculate median of three values
fn median(a: f32, b: f32, c: f32) f32 {
    return @max(@min(a, b), @min(@max(a, b), c));
}

/// Returns +1 for positive/zero, -1 for negative (never returns 0)
/// This is critical for MSDF sign calculations
fn nonZeroSign(n: f32) f32 {
    return if (n >= 0.0) 1.0 else -1.0;
}

/// Safely normalize a vector, returning a fallback if length is too small
fn normalizeVector(x: f32, y: f32) struct { x: f32, y: f32 } {
    const len_sq = x * x + y * y;
    if (len_sq < 0.0001) { // ~0.01 pixels
        return .{ .x = 0.0, .y = 1.0 }; // Safe fallback (unit Y vector)
    }
    const len = @sqrt(len_sq);
    return .{ .x = x / len, .y = y / len };
}

/// Apply pseudo-distance refinement for points near corners/endpoints
/// This prevents artifacts at sharp corners by using perpendicular distance when appropriate
fn distanceToPerpendicularDistance(
    signed_dist: *f32,
    param: f32,
    origin_x: f32,
    origin_y: f32,
    p0_x: f32,
    p0_y: f32, // Start point
    p1_x: f32,
    p1_y: f32, // End point
    dir0_x: f32,
    dir0_y: f32, // Tangent at start
    dir1_x: f32,
    dir1_y: f32, // Tangent at end
) void {
    // If param < 0: point is before segment start
    if (param < 0.0) {
        const dir = normalizeVector(dir0_x, dir0_y);
        const aq_x = origin_x - p0_x;
        const aq_y = origin_y - p0_y;
        const ts = aq_x * dir.x + aq_y * dir.y;

        if (ts < 0.0) {
            // Point projects behind start - use perpendicular distance
            const perp_dist = aq_x * dir.y - aq_y * dir.x; // Cross product
            if (@abs(perp_dist) <= @abs(signed_dist.*)) {
                signed_dist.* = perp_dist;
            }
        }
    }
    // If param > 1: point is after segment end
    else if (param > 1.0) {
        const dir = normalizeVector(dir1_x, dir1_y);
        const bq_x = origin_x - p1_x;
        const bq_y = origin_y - p1_y;
        const ts = bq_x * dir.x + bq_y * dir.y;

        if (ts > 0.0) {
            // Point projects beyond end - use perpendicular distance
            const perp_dist = bq_x * dir.y - bq_y * dir.x; // Cross product
            if (@abs(perp_dist) <= @abs(signed_dist.*)) {
                signed_dist.* = perp_dist;
            }
        }
    }
}

/// MSDF generation for a single glyph
pub const MSDFGenerator = struct {
    width: u32,
    height: u32,
    range: f32, // Distance range in pixels
    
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
        
        // Calculate translation to center the glyph in the texture
        const glyph_width = (outline.xmax - outline.xmin) * scale;
        const glyph_height = (outline.ymax - outline.ymin) * scale;
        const texture_width = @as(f32, @floatFromInt(self.width));
        const texture_height = @as(f32, @floatFromInt(self.height));
        const translate_x = outline.xmin * scale - (texture_width - glyph_width) / 2.0;
        const translate_y = outline.ymin * scale - (texture_height - glyph_height) / 2.0;

        // Process each pixel (flip Y so texture is top-down, Y=0 at top)
        var y: u32 = 0;
        while (y < self.height) : (y += 1) {
            var x: u32 = 0;
            while (x < self.width) : (x += 1) {
                // Pixel position in texture space
                const px = @as(f32, @floatFromInt(x)) + 0.5 + translate_x;
                const py = @as(f32, @floatFromInt(y)) + 0.5 + translate_y;
                
                // Calculate MSDF value at this pixel
                const msdf = try self.calculateMSDFAtPoint(outline, px, py, scale);
                
                // Store in output buffer with Y-flip
                const flipped_y = self.height - 1 - y;
                const idx = (flipped_y * self.width + x) * 3;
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
    
    /// Check if a point is inside the shape using winding number test
    /// Shoots a ray to the right and counts crossings
    /// Handles both line segments and quadratic Bezier curves
    pub fn isInside(outline: ttf_parser.GlyphOutline, px: f32, py: f32, scale: f32) bool {
        var winding: i32 = 0;

        for (outline.contours) |contour| {
            if (contour.points.len == 0) continue;

            var i: usize = 0;
            while (i < contour.points.len) : (i += 1) {
                const p0 = contour.points[i];
                const p1 = contour.points[(i + 1) % contour.points.len];

                // Check if this is a curve
                const is_curve = !p1.on_curve and i + 1 < contour.points.len;

                if (is_curve) {
                    // Quadratic Bezier curve: p0 (on) -> p1 (control) -> p2 (on)
                    const p2 = contour.points[(i + 2) % contour.points.len];

                    // Sample the curve to check crossings
                    // Use 10 samples for curves
                    var sample: u32 = 0;
                    while (sample < 10) : (sample += 1) {
                        const t0 = @as(f32, @floatFromInt(sample)) / 10.0;
                        const t1 = @as(f32, @floatFromInt(sample + 1)) / 10.0;

                        // Evaluate quadratic Bezier at t0 and t1
                        const s0 = 1.0 - t0;
                        const y0 = s0 * s0 * p0.y + 2.0 * s0 * t0 * p1.y + t0 * t0 * p2.y;
                        const x0 = s0 * s0 * p0.x + 2.0 * s0 * t0 * p1.x + t0 * t0 * p2.x;

                        const s1 = 1.0 - t1;
                        const y1 = s1 * s1 * p0.y + 2.0 * s1 * t1 * p1.y + t1 * t1 * p2.y;
                        const x1 = s1 * s1 * p0.x + 2.0 * s1 * t1 * p1.x + t1 * t1 * p2.x;

                        const y0s = y0 * scale;
                        const y1s = y1 * scale;

                        if ((y0s <= py and y1s > py) or (y1s <= py and y0s > py)) {
                            const x0s = x0 * scale;
                            const x1s = x1 * scale;
                            const t = (py - y0s) / (y1s - y0s);
                            const x_cross = x0s + t * (x1s - x0s);

                            if (x_cross > px) {
                                if (y1s > y0s) {
                                    winding += 1;
                                } else {
                                    winding -= 1;
                                }
                            }
                        }
                    }

                    i += 1; // Skip control point
                } else {
                    // Straight line
                    const y0 = p0.y * scale;
                    const y1 = p1.y * scale;

                    if ((y0 <= py and y1 > py) or (y1 <= py and y0 > py)) {
                        const x0 = p0.x * scale;
                        const x1 = p1.x * scale;
                        const t = (py - y0) / (y1 - y0);
                        const x_cross = x0 + t * (x1 - x0);

                        if (x_cross > px) {
                            if (y1 > y0) {
                                winding += 1;
                            } else {
                                winding -= 1;
                            }
                        }
                    }
                }
            }
        }

        return winding != 0;
    }

    /// Calculate MSDF value at a specific point (public for error correction)
    pub fn calculateMSDFAtPoint(
        self: *MSDFGenerator,
        outline: ttf_parser.GlyphOutline,
        px: f32,
        py: f32,
        scale: f32,
    ) !MSDFValue {
        // Track closest UNSIGNED distance per color channel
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
                
                // Get the edge color (assigned by edge coloring algorithm)
                const edge_color = p0.edge_color;
                
                // Check if this is a line or a quadratic Bezier curve
                const is_curve = !p1.on_curve and i + 1 < contour.points.len;
                
                // Calculate distance for this edge
                const result = if (is_curve) blk: {
                    // Quadratic Bezier: p0 (on) -> p1 (control) -> p2 (on)
                    const p2 = contour.points[(i + 2) % contour.points.len];
                    const res = signedDistanceToQuadraticBezier(
                        px,
                        py,
                        p0.x * scale,
                        p0.y * scale,
                        p1.x * scale,
                        p1.y * scale,
                        p2.x * scale,
                        p2.y * scale,
                    );
                    i += 1; // Skip the control point
                    break :blk res;
                } else blk: {
                    // Straight line
                    break :blk signedDistanceToLine(
                        px,
                        py,
                        p0.x * scale,
                        p0.y * scale,
                        p1.x * scale,
                        p1.y * scale,
                    );
                };
                
                // Use UNSIGNED distance for now
                const dist = @abs(result.distance);
                
                // Assign to channels based on EDGE COLOR
                if (edge_color.hasRed()) {
                    min_dist_r = @min(min_dist_r, dist);
                }
                if (edge_color.hasGreen()) {
                    min_dist_g = @min(min_dist_g, dist);
                }
                if (edge_color.hasBlue()) {
                    min_dist_b = @min(min_dist_b, dist);
                }
            }
        }

        // Use winding test to determine global sign (inside/outside)
        const inside = isInside(outline, px, py, scale);
        const sign: f32 = if (inside) 1.0 else -1.0;

        // Apply sign to all channels
        const signed_r = sign * min_dist_r;
        const signed_g = sign * min_dist_g;
        const signed_b = sign * min_dist_b;

        // Normalize to [0, 1] range where 0.5 is the edge
        const range = self.range;
        return MSDFValue{
            .r = 0.5 + std.math.clamp(signed_r / (2.0 * range), -0.5, 0.5),
            .g = 0.5 + std.math.clamp(signed_g / (2.0 * range), -0.5, 0.5),
            .b = 0.5 + std.math.clamp(signed_b / (2.0 * range), -0.5, 0.5),
        };
    }

    /// Apply error correction to fix MSDF artifacts
    /// Based on msdfgen's legacy error correction algorithm
    fn errorCorrection(self: *MSDFGenerator, output: []f32) void {
        const threshold = 1.0 / @as(f32, @floatFromInt(self.width)); // ~1 pixel threshold

        // Use a simple in-place algorithm: scan and fix clashes immediately
        // This avoids needing dynamic allocation

        // First pass: detect and fix orthogonal clashes (up/down/left/right)
        var y: u32 = 0;
        while (y < self.height) : (y += 1) {
            var x: u32 = 0;
            while (x < self.width) : (x += 1) {
                const idx = (y * self.width + x) * 3;
                const pixel = output[idx .. idx + 3];

                var has_clash = false;

                // Check left neighbor
                if (x > 0) {
                    const left_idx = (y * self.width + (x - 1)) * 3;
                    if (detectClash(pixel, output[left_idx .. left_idx + 3], threshold)) {
                        has_clash = true;
                    }
                }
                // Check right neighbor
                if (x + 1 < self.width) {
                    const right_idx = (y * self.width + (x + 1)) * 3;
                    if (detectClash(pixel, output[right_idx .. right_idx + 3], threshold)) {
                        has_clash = true;
                    }
                }
                // Check top neighbor
                if (y > 0) {
                    const top_idx = ((y - 1) * self.width + x) * 3;
                    if (detectClash(pixel, output[top_idx .. top_idx + 3], threshold)) {
                        has_clash = true;
                    }
                }
                // Check bottom neighbor
                if (y + 1 < self.height) {
                    const bottom_idx = ((y + 1) * self.width + x) * 3;
                    if (detectClash(pixel, output[bottom_idx .. bottom_idx + 3], threshold)) {
                        has_clash = true;
                    }
                }

                // Fix clash immediately
                if (has_clash) {
                    const med = median(pixel[0], pixel[1], pixel[2]);
                    output[idx] = med;
                    output[idx + 1] = med;
                    output[idx + 2] = med;
                }
            }
        }

        // Second pass: detect and fix diagonal clashes
        y = 0;
        while (y < self.height) : (y += 1) {
            var x: u32 = 0;
            while (x < self.width) : (x += 1) {
                const idx = (y * self.width + x) * 3;
                const pixel = output[idx .. idx + 3];

                var has_clash = false;
                const diag_threshold = threshold * 1.414; // sqrt(2) for diagonal distance

                // Check diagonal neighbors
                if (x > 0 and y > 0) {
                    const tl_idx = ((y - 1) * self.width + (x - 1)) * 3;
                    if (detectClash(pixel, output[tl_idx .. tl_idx + 3], diag_threshold)) {
                        has_clash = true;
                    }
                }
                if (x + 1 < self.width and y > 0) {
                    const tr_idx = ((y - 1) * self.width + (x + 1)) * 3;
                    if (detectClash(pixel, output[tr_idx .. tr_idx + 3], diag_threshold)) {
                        has_clash = true;
                    }
                }
                if (x > 0 and y + 1 < self.height) {
                    const bl_idx = ((y + 1) * self.width + (x - 1)) * 3;
                    if (detectClash(pixel, output[bl_idx .. bl_idx + 3], diag_threshold)) {
                        has_clash = true;
                    }
                }
                if (x + 1 < self.width and y + 1 < self.height) {
                    const br_idx = ((y + 1) * self.width + (x + 1)) * 3;
                    if (detectClash(pixel, output[br_idx .. br_idx + 3], diag_threshold)) {
                        has_clash = true;
    }
                }

                // Fix clash immediately
                if (has_clash) {
                    const med = median(pixel[0], pixel[1], pixel[2]);
                    output[idx] = med;
                    output[idx + 1] = med;
                    output[idx + 2] = med;
                }
            }
        }
    }

    /// Detect if two pixels clash (have significantly different channel values)
    fn detectClash(a: []const f32, b: []const f32, threshold: f32) bool {
        // Sort channels by absolute difference (bubble sort for 3 elements)
        var a0 = a[0];
        var a1 = a[1];
        var a2 = a[2];
        var b0 = b[0];
        var b1 = b[1];
        var b2 = b[2];

        // Sort so (a0,b0), (a1,b1), (a2,b2) are ordered by decreasing difference
        if (@abs(b0 - a0) < @abs(b1 - a1)) {
            const tmp_a = a0;
            const tmp_b = b0;
            a0 = a1;
            b0 = b1;
            a1 = tmp_a;
            b1 = tmp_b;
        }
        if (@abs(b1 - a1) < @abs(b2 - a2)) {
            const tmp_a = a1;
            const tmp_b = b1;
            a1 = a2;
            b1 = b2;
            a2 = tmp_a;
            b2 = tmp_b;
            if (@abs(b0 - a0) < @abs(b1 - a1)) {
                const tmp_a2 = a0;
                const tmp_b2 = b0;
                a0 = a1;
                b0 = b1;
                a1 = tmp_a2;
                b1 = tmp_b2;
            }
        }

        // Clash if:
        // 1. Second-biggest difference is >= threshold
        // 2. Other pixel is not already equalized (all channels equal)
        // 3. Pixel a is farther from edge (0.5) than pixel b
        const second_diff = @abs(b1 - a1);
        const other_equalized = (b0 == b1 and b0 == b2);
        const a_farther = @abs(a2 - 0.5) >= @abs(b2 - 0.5);

        return second_diff >= threshold and !other_equalized and a_farther;
    }
};

/// Result of distance calculation with parameter
const DistanceResult = struct {
    distance: f32,
    param: f32, // Parameter along the edge (0 = start, 1 = end)
};

/// Calculate SIGNED distance from point to line segment with parameter
/// Positive = left side of the edge, Negative = right side
fn signedDistanceToLine(px: f32, py: f32, x0: f32, y0: f32, x1: f32, y1: f32) DistanceResult {
    const ab_x = x1 - x0;
    const ab_y = y1 - y0;
    const ap_x = px - x0;
    const ap_y = py - y0;
    
    const len_sq = ab_x * ab_x + ab_y * ab_y;
    
    if (len_sq < 0.001) {
        // Degenerate edge
        return .{ .distance = @sqrt(ap_x * ap_x + ap_y * ap_y), .param = 0.0 };
    }
    
    // Parameter t along line
    const t = (ap_x * ab_x + ap_y * ab_y) / len_sq;
    
    // Distance depends on whether point projects onto segment
    const dist: f32 = if (t > 0 and t < 1) blk: {
        // Perpendicular distance
        const len = @sqrt(len_sq);
        break :blk @abs(ap_x * ab_y - ap_y * ab_x) / len;
    } else blk: {
        // Distance to nearest endpoint
        const ep_x = if (t <= 0) x0 else x1;
        const ep_y = if (t <= 0) y0 else y1;
        const dx = px - ep_x;
        const dy = py - ep_y;
        break :blk @sqrt(dx * dx + dy * dy);
    };
        
    // Sign from cross product (CRITICAL: consistent orientation)
    // Cross product: positive = LEFT of edge, negative = RIGHT of edge
    const cross = ap_x * ab_y - ap_y * ab_x;
    return .{ .distance = nonZeroSign(cross) * dist, .param = t };
}

/// Calculate SIGNED distance from point to quadratic Bezier curve with parameter
/// Solves cubic equation to find exact closest point
fn signedDistanceToQuadraticBezier(
    px: f32,
    py: f32,
    x0: f32,
    y0: f32, // Start point
    x1: f32,
    y1: f32, // Control point
    x2: f32,
    y2: f32, // End point
) DistanceResult {
    const equation_solver = @import("equation_solver.zig");
    
    // Vectors relative to query point
    const qa_x = x0 - px;
    const qa_y = y0 - py;
    const qb_x = x2 - px;
    const qb_y = y2 - py;
    
    // Bezier derivatives
    const ab_x = x1 - x0; // First derivative coefficient
    const ab_y = y1 - y0;
    const br_x = (x2 - x1) - ab_x; // Second derivative coefficient
    const br_y = (y2 - y1) - ab_y;
    
    // Solve cubic equation: d/dt[|B(t) - P|^2] = 0
    // Coefficients for t^3 + at^2 + bt + c = 0
    const a = br_x * br_x + br_y * br_y;
    const b = 3.0 * (ab_x * br_x + ab_y * br_y);
    const c = 2.0 * (ab_x * ab_x + ab_y * ab_y) + (qa_x * br_x + qa_y * br_y);
    const d = qa_x * ab_x + qa_y * ab_y;
    
    const solutions = equation_solver.solveCubic(a, b, c, d);
    
    // Start with distance to first endpoint
    var min_distance = @sqrt(qa_x * qa_x + qa_y * qa_y);
    var best_sign: f32 = 1.0;
    var best_param: f32 = 0.0;

    // Direction at start for sign
    // Use qa × ab (point_to_query × tangent) to match line sign convention
    if (ab_x * ab_x + ab_y * ab_y > 0.0001) {
        const cross_a = qa_x * ab_y - qa_y * ab_x;
        best_sign = nonZeroSign(cross_a);
    }
    
    // Check distance to second endpoint
    const dist_b = @sqrt(qb_x * qb_x + qb_y * qb_y);
    if (dist_b < min_distance) {
        min_distance = dist_b;
        best_param = 1.0;
        // Direction at end
        const end_dir_x = x2 - x1;
        const end_dir_y = y2 - y1;
        if (end_dir_x * end_dir_x + end_dir_y * end_dir_y > 0.0001) {
            const cross_b = qb_x * end_dir_y - qb_y * end_dir_x;
            best_sign = nonZeroSign(cross_b);
        }
    }
    
    // Check all solutions in [0, 1]
    for (0..solutions.count) |i| {
        const t = solutions.solutions[i];
        if (t > 0 and t < 1) {
            // Point on curve: B(t) = (1-t)^2*P0 + 2*t*(1-t)*P1 + t^2*P2
            // Equivalently: B(t) = P0 + 2*t*ab + t^2*br (relative to query)
            const qe_x = qa_x + 2.0 * t * ab_x + t * t * br_x;
            const qe_y = qa_y + 2.0 * t * ab_y + t * t * br_y;
            const dist = @sqrt(qe_x * qe_x + qe_y * qe_y);
            
            if (dist < min_distance) {
                min_distance = dist;
                best_param = t;
                // Tangent: B'(t) = 2*(1-t)*ab + 2*t*br = 2*(ab + t*br)
                const tangent_x = ab_x + t * br_x;
                const tangent_y = ab_y + t * br_y;
                // Cross product for sign: qe × tangent (point_to_query × tangent)
                const cross = qe_x * tangent_y - qe_y * tangent_x;
                best_sign = nonZeroSign(cross);
            }
        }
    }
    
    return .{ .distance = best_sign * min_distance, .param = best_param };
}

/// Check if a point is inside the glyph outline using ray casting
pub fn isPointInside(outline: ttf_parser.GlyphOutline, px: f32, py: f32, scale: f32) bool {
    // Use non-zero winding rule (track direction of crossings)
    var winding: i32 = 0;
    
    for (outline.contours) |contour| {
        if (contour.points.len == 0) continue;
        
        var i: usize = 0;
        while (i < contour.points.len) {
            const p0 = contour.points[i];
            const next_i = (i + 1) % contour.points.len;
            const p1 = contour.points[next_i];
            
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
                        // Add 1 for upward crossing, subtract 1 for downward
                        if (y1 > y0) {
                            winding += 1;
                        } else {
                            winding -= 1;
                        }
                    }
                }
                i += 1;
            } else if (p0.on_curve and !p1.on_curve) {
                // Quadratic curve: need to find the next on-curve point
                const next_next_i = (i + 2) % contour.points.len;
                const p2 = contour.points[next_next_i];
                
                // Sample the curve for crossings
                const samples = 16; // Increased for better accuracy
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
                            // Add/subtract based on direction
                            if (y1 > y0) {
                                winding += 1;
                            } else {
                                winding -= 1;
                            }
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
    
    // Non-zero winding number means inside
    return winding != 0;
}
