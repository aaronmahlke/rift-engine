const std = @import("std");

/// Result of solving a cubic equation
pub const CubicResult = struct {
    solutions: [3]f32,
    count: u32,
};

/// Result of solving a quadratic equation
pub const QuadraticResult = struct {
    solutions: [2]f32,
    count: u32,
};

/// Solve quadratic equation: ax^2 + bx + c = 0
pub fn solveQuadratic(a: f32, b: f32, c: f32) QuadraticResult {
    var result = QuadraticResult{
        .solutions = undefined,
        .count = 0,
    };
    
    // a == 0 -> linear equation
    if (a == 0 or @abs(b) > 1e12 * @abs(a)) {
        // b == 0 -> no solution (or infinite solutions)
        if (b == 0) {
            if (c == 0) {
                result.count = std.math.maxInt(u32); // Infinite solutions (0 == 0)
            }
            return result;
        }
        result.solutions[0] = -c / b;
        result.count = 1;
        return result;
    }
    
    const discriminant = b * b - 4 * a * c;
    if (discriminant > 0) {
        const sqrt_d = @sqrt(discriminant);
        result.solutions[0] = (-b + sqrt_d) / (2 * a);
        result.solutions[1] = (-b - sqrt_d) / (2 * a);
        result.count = 2;
    } else if (discriminant == 0) {
        result.solutions[0] = -b / (2 * a);
        result.count = 1;
    }
    
    return result;
}

/// Solve normalized cubic equation: x^3 + ax^2 + bx + c = 0
fn solveCubicNormed(a: f32, b: f32, c: f32) CubicResult {
    var result = CubicResult{
        .solutions = undefined,
        .count = 0,
    };
    
    const a2 = a * a;
    const q = (a2 - 3 * b) / 9.0;
    const r = (a * (2 * a2 - 9 * b) + 27 * c) / 54.0;
    const r2 = r * r;
    const q3 = q * q * q;
    const a_third = a / 3.0;
    
    if (r2 < q3) {
        // Three real roots
        var t = r / @sqrt(q3);
        if (t < -1) t = -1;
        if (t > 1) t = 1;
        t = std.math.acos(t);
        const q_sqrt = -2 * @sqrt(q);
        result.solutions[0] = q_sqrt * @cos(t / 3.0) - a_third;
        result.solutions[1] = q_sqrt * @cos((t + 2 * std.math.pi) / 3.0) - a_third;
        result.solutions[2] = q_sqrt * @cos((t - 2 * std.math.pi) / 3.0) - a_third;
        result.count = 3;
    } else {
        // One real root (possibly two if u == v)
        const sign: f32 = if (r < 0) 1 else -1;
        const u = sign * std.math.pow(f32, @abs(r) + @sqrt(r2 - q3), 1.0 / 3.0);
        const v = if (u == 0) 0 else q / u;
        result.solutions[0] = (u + v) - a_third;
        result.count = 1;
        
        if (u == v or @abs(u - v) < 1e-12 * @abs(u + v)) {
            result.solutions[1] = -0.5 * (u + v) - a_third;
            result.count = 2;
        }
    }
    
    return result;
}

/// Solve cubic equation: ax^3 + bx^2 + cx + d = 0
pub fn solveCubic(a: f32, b: f32, c: f32, d: f32) CubicResult {
    if (a != 0) {
        const bn = b / a;
        // Above this ratio, the numerical error gets larger than if we treated a as zero
        if (@abs(bn) < 1e6) {
            return solveCubicNormed(bn, c / a, d / a);
        }
    }
    
    // Fall back to quadratic
    const quad_result = solveQuadratic(b, c, d);
    var result = CubicResult{
        .solutions = undefined,
        .count = quad_result.count,
    };
    result.solutions[0] = quad_result.solutions[0];
    if (quad_result.count >= 2) {
        result.solutions[1] = quad_result.solutions[1];
    }
    return result;
}




