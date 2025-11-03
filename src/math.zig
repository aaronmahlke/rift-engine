const std = @import("std");

pub const Mat4 = extern struct {
    data: [16]f32,

    pub fn identity() Mat4 {
        return Mat4{
            .data = [16]f32{
                1.0, 0.0, 0.0, 0.0,
                0.0, 1.0, 0.0, 0.0,
                0.0, 0.0, 1.0, 0.0,
                0.0, 0.0, 0.0, 1.0,
            },
        };
    }

    pub fn rotateZ(angle: f32) Mat4 {
        const c = @cos(angle);
        const s = @sin(angle);
        return Mat4{
            .data = [16]f32{
                c,   s,   0.0, 0.0,
                -s,  c,   0.0, 0.0,
                0.0, 0.0, 1.0, 0.0,
                0.0, 0.0, 0.0, 1.0,
            },
        };
    }

    pub fn ortho(left: f32, right: f32, bottom: f32, top: f32, near: f32, far: f32) Mat4 {
        const width = right - left;
        const height = top - bottom;
        const depth = far - near;

        return Mat4{
            .data = [16]f32{
                2.0 / width, 0.0,          0.0,          0.0,
                0.0,         2.0 / height, 0.0,          0.0,
                0.0,         0.0,          -2.0 / depth, 0.0,
                -(right + left) / width, -(top + bottom) / height, -(far + near) / depth, 1.0,
            },
        };
    }
};

pub const UniformBufferObject = extern struct {
    model: Mat4,
    view: Mat4,
    proj: Mat4,
};

