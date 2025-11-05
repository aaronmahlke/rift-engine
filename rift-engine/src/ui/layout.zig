/// Computed layout for an element (output from layout engine)
pub const Layout = struct {
    /// Measured intrinsic size (from Pass 1)
    measured_width: f32 = 0.0,
    measured_height: f32 = 0.0,
    
    /// Resolved dimensions after sizing passes (from Pass 2 & 3)
    resolved_width: f32 = 0.0,
    resolved_height: f32 = 0.0,
    
    /// Content box position (inside padding and border)
    content_x: f32 = 0.0,
    content_y: f32 = 0.0,
    content_width: f32 = 0.0,
    content_height: f32 = 0.0,
    
    /// Border box position (outside border, inside margin)
    border_x: f32 = 0.0,
    border_y: f32 = 0.0,
    border_width: f32 = 0.0,
    border_height: f32 = 0.0,
    
    /// Margin box position (outermost)
    margin_x: f32 = 0.0,
    margin_y: f32 = 0.0,
    margin_width: f32 = 0.0,
    margin_height: f32 = 0.0,
    
    // Legacy compatibility (Phase 1)
    x: f32 = 0.0,
    y: f32 = 0.0,
    width: f32 = 0.0,
    height: f32 = 0.0,
    
    /// Check if a point is inside this layout
    pub fn contains(self: Layout, px: f32, py: f32) bool {
        return px >= self.border_x and 
               px <= self.border_x + self.border_width and
               py >= self.border_y and 
               py <= self.border_y + self.border_height;
    }
};
