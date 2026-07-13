const std = @import("std");

pub const modulus: u256 = (@as(u256, 1) << 255) - 19;
const modulus_wide: u512 = @as(u512, modulus);

const limb_count: usize = 5;
const limb_bits: usize = 51;
const limb_mask: u64 = (@as(u64, 1) << limb_bits) - 1;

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

        pub fn assertValid(self: Self) void {
            switch (reprentation) {
                .loose => {
                    for (self.limbs) |limb| {
                        std.debug.assert(limb <= (@as(u64, 1) << 52));
                    }
                },
                .reduced, .canonical => {
                    for (self.limbs) |limb| {
                        std.debug.assert(limb <= limb_mask);
                    }
                },
            }
        }
    };
}

pub const Loose = Element(.loose);
pub const Reduced = Element(.reduced);
pub const Canonical = Element(.canonical);

pub fn zero() Reduced {
    return Reduced.zero();
}

pub fn succ(x: Reduced) Reduced {
    return fromWideReduced(toWide(x) + 1);
}

fn toWide(x: anytype) u512 {
    const T = @TypeOf(x);
    comptime {
        if (!@hasDecl(T, "repr")) {
            @compileError("p25519.toWide expects an Element representation");
        }
    }

    var value: u512 = 0;
    inline for (0..limb_count) |i| {
        value += @as(u512, x.limbs[i]) << (limb_bits * i);
    }

    return value;
}

fn fromWideReduced(value: u512) Reduced {
    return .{ .limbs = fromWideCanonical(value).limbs };
}

fn fromWideCanonical(value: u512) Canonical {
    var x: u256 = @intCast(value % modulus_wide);
    var limbs: [limb_count]i64 = undefined;

    inline for (0..limb_count) |i| {
        limbs[i] = @intCast(x & limb_mask);
        x >>= limb_bits;
    }

    const out = Canonical{
        .limbs = limbs,
    };

    return out.assertValid();
}

pub fn isZero(x: Reduced) bool {
    return eql(x, zero());
}

fn normalize(x: Reduced) Reduced {
    const xx = fromWideCanonical(toWide(x));
    return fromWideReduced(toWide(xx) % modulus_wide);
}

pub fn eql(x: Reduced, y: Reduced) bool {
    const xx = normalize(x);
    const yy = normalize(y);

    var diff: u64 = 0;
    inline for (0..limb_count) |i| {
        diff |= xx.limbs[i] ^ yy.limbs[i];
    }

    return diff == 0;
}

pub fn add(x: Reduced, y: Reduced) Loose {
    var out: Loose = undefined;
    inline for (0..limb_count) |i| {
        out.limbs[i] = x.limbs[i] + y.limbs[i];
    }
    out.assertValid();

    return out;
}

pub fn sub(x: Reduced, y: Reduced) Reduced {
    return fromWideCanonical(toWide(x) + modulus_wide - toWide(y));
}

pub fn neg(x: Reduced) Reduced {
    if (isZero(x)) return zero();

    return fromWideReduced(modulus_wide - toWide(x));
}
