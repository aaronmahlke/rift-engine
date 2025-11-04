const std = @import("std");
const Font = @import("../text/font.zig").Font;

/// Text measurement for layout calculations
pub const TextMeasure = struct {
    font: *const Font,
    
    pub fn init(font: *const Font) TextMeasure {
        return .{ .font = font };
    }
    
    /// Measure text dimensions at a given font size
    pub fn measure(self: *const TextMeasure, text: []const u8, font_size: f32) TextSize {
        var width: f32 = 0.0;
        var max_height: f32 = 0.0;
        
        for (text) |char| {
            const glyph_data = self.font.glyphs.get(char) orelse continue;
            
            // Glyph metrics are already in normalized units (scaled by font units)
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
        // Font line height is pre-calculated, scale it to font size
        return self.font.line_height * font_size;
    }
};

pub const TextSize = struct {
    width: f32,
    height: f32,
};

