pub const Representation = enum {
    loose,
    reduced,
    canonical,
};

pub fn Element(comptime repr: Representation) type {
    return struct {
        const Self = @This();

        limbs: [10]i64,

        pub const reprentation = repr;

        pub fn zero() Self {
            return .{
                .limbs = [_]i64{0} ** 10,
            };
        }
    };
}

pub const Loose = Element(.loose);
pub const Reduced = Element(.reduced);
pub const Canonical = Element(.canonical);
