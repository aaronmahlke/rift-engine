const std = @import("std");
const TextRenderer = @import("../text/text_renderer.zig").TextRenderer;

/// Text measurement for layout calculations with dynamic font loading
pub const TextMeasure = struct {
    text_renderer: *TextRenderer,
    
    pub fn init(text_renderer: *TextRenderer) TextMeasure {
        return .{ .text_renderer = text_renderer };
    }
    
    /// Measure text dimensions at a given font size
    pub fn measure(self: *const TextMeasure, text: []const u8, font_size: f32) TextSize {
        // Round to nearest integer for font atlas lookup
        const pixel_size: u32 = @intFromFloat(@round(font_size));
        if (pixel_size == 0) return .{ .width = 0, .height = 0 };
        
        // Get or load font at this size
        const font = self.text_renderer.getOrLoadFont(pixel_size) catch {
            // If font loading fails, return zero size
            std.log.warn("Failed to load font at {}px for text measurement", .{pixel_size});
            return .{ .width = 0, .height = 0 };
        };
        
        var width: f32 = 0.0;
        var max_height: f32 = 0.0;
        
        for (text) |char| {
            const glyph_data = font.glyphs.get(char) orelse continue;
            
            // Glyph metrics are already in normalized units
            // advance and plane bounds are pre-scaled, so we multiply by font size
            const advance = glyph_data.advance * font_size;
            const height = (glyph_data.plane_top - glyph_data.plane_bottom) * font_size;
            
            width += advance;
            max_height = @max(max_height, height);
        }
        
        return TextSize{
            .width = width,
            .height = max_height,
        };
    }
    
    /// Get line height for a font size (for vertical spacing)
    pub fn lineHeight(self: *const TextMeasure, font_size: f32) f32 {
        const pixel_size: u32 = @intFromFloat(@round(font_size));
        if (pixel_size == 0) return 0;
        
        const font = self.text_renderer.getOrLoadFont(pixel_size) catch {
            std.log.warn("Failed to load font at {}px for line height measurement", .{pixel_size});
            return font_size; // Fallback to font_size itself
        };
        
        // Font line height is pre-calculated, scale it to font size
        return font.line_height * font_size;
    }
};

pub const TextSize = struct {
    width: f32,
    height: f32,
};

