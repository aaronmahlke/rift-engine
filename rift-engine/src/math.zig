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

    pub fn rotateX(angle: f32) Mat4 {
        const c = @cos(angle);
        const s = @sin(angle);
        return Mat4{
            .data = [16]f32{
                1.0, 0.0, 0.0, 0.0,
                0.0, c,   s,   0.0,
                0.0, -s,  c,   0.0,
                0.0, 0.0, 0.0, 1.0,
            },
        };
    }

    pub fn rotateY(angle: f32) Mat4 {
        const c = @cos(angle);
        const s = @sin(angle);
        return Mat4{
            .data = [16]f32{
                c,   0.0, -s,  0.0,
                0.0, 1.0, 0.0, 0.0,
                s,   0.0, c,   0.0,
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

    pub fn transpose(self: Mat4) Mat4 {
        return Mat4{
            .data = [16]f32{
                self.data[0], self.data[4], self.data[8],  self.data[12],
                self.data[1], self.data[5], self.data[9],  self.data[13],
                self.data[2], self.data[6], self.data[10], self.data[14],
                self.data[3], self.data[7], self.data[11], self.data[15],
            },
        };
    }

    pub fn multiply(a: Mat4, b: Mat4) Mat4 {
        var result: Mat4 = undefined;
        for (0..4) |row| {
            for (0..4) |col| {
                var sum: f32 = 0.0;
                for (0..4) |i| {
                    sum += a.data[row * 4 + i] * b.data[i * 4 + col];
                }
                result.data[row * 4 + col] = sum;
            }
        }
        return result;
    }

    pub fn translate(x: f32, y: f32, z: f32) Mat4 {
        return Mat4{
            .data = [16]f32{
                1.0, 0.0, 0.0, 0.0,
                0.0, 1.0, 0.0, 0.0,
                0.0, 0.0, 1.0, 0.0,
                x,   y,   z,   1.0,
            },
        };
    }

    pub fn perspective(fov: f32, aspect: f32, near: f32, far: f32) Mat4 {
        const tan_half_fov = @tan(fov / 2.0);
        return Mat4{
            .data = [16]f32{
                1.0 / (aspect * tan_half_fov), 0.0,                 0.0,                                0.0,
                0.0,                           -1.0 / tan_half_fov, 0.0,                                0.0, // Negative for Vulkan Y-flip
                0.0,                           0.0,                 -(far + near) / (far - near),       -1.0,
                0.0,                           0.0,                 -(2.0 * far * near) / (far - near), 0.0,
            },
        };
    }

    pub fn ortho(left: f32, right: f32, bottom: f32, top: f32, near: f32, far: f32) Mat4 {
        const width = right - left;
        const height = top - bottom;
        const depth = far - near;

        return Mat4{
            .data = [16]f32{
                2.0 / width,             0.0,                      0.0,                   0.0,
                0.0,                     2.0 / height,             0.0,                   0.0,
                0.0,                     0.0,                      -2.0 / depth,          0.0,
                -(right + left) / width, -(top + bottom) / height, -(far + near) / depth, 1.0,
            },
        };
    }
};

pub const UniformBufferObject = extern struct {
    view: Mat4,
    proj: Mat4,
};

pub const PushConstants = extern struct {
    model: Mat4,
};
