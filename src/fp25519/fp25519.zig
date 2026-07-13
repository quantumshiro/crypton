const std = @import("std");

pub const modulus: u256 = (@as(u256, 1) << 255) - 19;
const modulus_wide: u512 = @as(u512, modulus);

pub const limb_count: usize = 5;
pub const limb_bits: usize = 51;
const limb_radix: u64 = @as(u64, 1) << limb_bits;
const limb_mask: u64 = limb_radix - 1;

pub const Representation = enum {
    loose,
    reduced,
    canonical,
};

pub fn limbBound(comptime representation: Representation) u128 {
    return switch (representation) {
        .loose => @as(u128, 1) << 52,
        .reduced, .canonical => @as(u128, 1) << 51,
    };
}

pub fn Element(comptime representation: Representation) type {
    return struct {
        const Self = @This();

        limbs: [limb_count]u64,

        pub const repr = representation;
        pub const limb_bound = limbBound(representation);

        pub fn assertValid(self: Self) void {
            for (self.limbs) |limb| {
                std.debug.assert(@as(u128, limb) < limb_bound);
            }
        }
    };
}

pub const Loose = Element(.loose);
pub const Reduced = Element(.reduced);
pub const Canonical = Element(.canonical);

pub const DecodeError = error{NonCanonical};
pub const InvertError = error{DivisionByZero};

pub const Terminal = struct {};

pub fn Product(comptime A: type, comptime B: type) type {
    return struct {
        fst: A,
        snd: B,
    };
}

pub fn Morphism(
    comptime label: []const u8,
    comptime Source_: type,
    comptime Target_: type,
    comptime map_fn: fn (Source_) Target_,
) type {
    return struct {
        pub const name = label;
        pub const Source = Source_;
        pub const Target = Target_;

        pub inline fn apply(input: Source) Target {
            return map_fn(input);
        }
    };
}

pub fn Identity(comptime Object: type) type {
    return struct {
        pub const name = "identity";
        pub const Source = Object;
        pub const Target = Object;

        pub inline fn apply(input: Source) Target {
            return input;
        }
    };
}

pub fn Compose(comptime G: type, comptime F: type) type {
    comptime {
        if (F.Target != G.Source) {
            @compileError(
                "cannot compose morphisms: the first codomain does not " ++
                    "match the second domain",
            );
        }
    }

    return struct {
        pub const name = "composition";
        pub const Source = F.Source;
        pub const Target = G.Target;

        pub inline fn apply(input: Source) Target {
            return G.apply(F.apply(input));
        }
    };
}

pub fn Pair(comptime F: type, comptime G: type) type {
    comptime {
        if (F.Source != G.Source) {
            @compileError("paired morphisms must have the same domain");
        }
    }

    return struct {
        pub const name = "pairing";
        pub const Source = F.Source;
        pub const Target = Product(F.Target, G.Target);

        pub inline fn apply(input: Source) Target {
            return .{
                .fst = F.apply(input),
                .snd = G.apply(input),
            };
        }
    };
}

pub fn First(comptime A: type, comptime B: type) type {
    return struct {
        pub const name = "pi_1";
        pub const Source = Product(A, B);
        pub const Target = A;

        pub inline fn apply(input: Source) Target {
            return input.fst;
        }
    };
}

pub fn Second(comptime A: type, comptime B: type) type {
    return struct {
        pub const name = "pi_2";
        pub const Source = Product(A, B);
        pub const Target = B;

        pub inline fn apply(input: Source) Target {
            return input.snd;
        }
    };
}

pub const ReducedPair = Product(Reduced, Reduced);

fn zeroMap(_: Terminal) Reduced {
    return .{ .limbs = [_]u64{0} ** limb_count };
}

fn multiplicativeIdentityMap(_: Terminal) Reduced {
    return fromWideReduced(1);
}

fn rawAddMap(input: ReducedPair) Loose {
    var out: Loose = undefined;

    inline for (0..limb_count) |i| {
        out.limbs[i] = input.fst.limbs[i] + input.snd.limbs[i];
    }

    out.assertValid();
    return out;
}

fn reduceLooseMap(input: Loose) Reduced {
    input.assertValid();
    return fromWideReduced(toWide(input));
}

fn negateMap(input: Reduced) Reduced {
    // p - 0 reduces back to 0, so no value-dependent branch is required here.
    return fromWideReduced(modulus_wide - toWide(input));
}

fn multiplyMap(input: ReducedPair) Reduced {
    return fromWideReduced(toWide(input.fst) * toWide(input.snd));
}

pub const Zero = Morphism(
    "additive identity",
    Terminal,
    Reduced,
    zeroMap,
);

pub const MultiplicativeIdentity = Morphism(
    "multiplicative identity",
    Terminal,
    Reduced,
    multiplicativeIdentityMap,
);

pub const RawAdd = Morphism(
    "raw limb addition",
    ReducedPair,
    Loose,
    rawAddMap,
);

pub const ReduceLoose = Morphism(
    "loose reduction",
    Loose,
    Reduced,
    reduceLooseMap,
);

/// add = ReduceLoose o RawAdd : F x F -> F
pub const Add = Compose(ReduceLoose, RawAdd);

pub const Negate = Morphism(
    "additive inverse",
    Reduced,
    Reduced,
    negateMap,
);

pub const Multiply = Morphism(
    "multiplication",
    ReducedPair,
    Reduced,
    multiplyMap,
);

pub const IdReduced = Identity(Reduced);
pub const FirstReduced = First(Reduced, Reduced);
pub const SecondReduced = Second(Reduced, Reduced);

pub const NegateSecond = Compose(Negate, SecondReduced);
pub const SubtractionInput = Pair(FirstReduced, NegateSecond);
pub const Subtract = Compose(Add, SubtractionInput);

pub const Diagonal = Pair(IdReduced, IdReduced);
pub const Square = Compose(Multiply, Diagonal);

pub inline fn zero() Reduced {
    return Zero.apply(.{});
}

pub inline fn multiplicativeIdentity() Reduced {
    return MultiplicativeIdentity.apply(.{});
}

pub inline fn addLoose(a: Reduced, b: Reduced) Loose {
    return RawAdd.apply(.{ .fst = a, .snd = b });
}

pub inline fn reduceLoose(value: Loose) Reduced {
    return ReduceLoose.apply(value);
}

pub inline fn add(a: Reduced, b: Reduced) Reduced {
    return Add.apply(.{ .fst = a, .snd = b });
}

pub inline fn neg(a: Reduced) Reduced {
    return Negate.apply(a);
}

pub inline fn sub(a: Reduced, b: Reduced) Reduced {
    return Subtract.apply(.{ .fst = a, .snd = b });
}

pub inline fn mul(a: Reduced, b: Reduced) Reduced {
    return Multiply.apply(.{ .fst = a, .snd = b });
}

pub inline fn square(a: Reduced) Reduced {
    return Square.apply(a);
}

pub fn normalize(a: Reduced) Canonical {
    return fromWideCanonical(toWide(a));
}

pub fn asReduced(a: Canonical) Reduced {
    return .{ .limbs = a.limbs };
}

pub fn eql(a: Reduced, b: Reduced) bool {
    const aa = normalize(a);
    const bb = normalize(b);

    var diff: u64 = 0;
    inline for (0..limb_count) |i| {
        diff |= aa.limbs[i] ^ bb.limbs[i];
    }
    return diff == 0;
}

pub fn isZero(a: Reduced) bool {
    return eql(a, zero());
}

pub fn pow(base_: Reduced, exponent: u256) Reduced {
    var base = base_;
    var accumulator = multiplicativeIdentity();

    var i: usize = 0;
    while (i < 256) : (i += 1) {
        const bit: u1 = @truncate(exponent >> @intCast(i));
        const product = mul(accumulator, base);
        accumulator = selectReduced(accumulator, product, bit);
        base = square(base);
    }

    return accumulator;
}

pub fn invert(a: Reduced) InvertError!Reduced {
    if (isZero(a)) return error.DivisionByZero;
    return pow(a, modulus - 2);
}

pub fn fromCanonicalBytes(bytes: [32]u8) DecodeError!Canonical {
    if ((bytes[31] & 0x80) != 0) return error.NonCanonical;

    const value = bytesToU256(bytes);
    if (value >= modulus) return error.NonCanonical;

    return fromWideCanonical(@as(u512, value));
}

pub fn fromX25519Bytes(input: [32]u8) Reduced {
    var bytes = input;
    bytes[31] &= 0x7f;
    return fromWideReduced(@as(u512, bytesToU256(bytes)));
}

pub fn toBytes(a: Canonical) [32]u8 {
    return u256ToBytes(@intCast(toWide(a)));
}

pub fn fromInteger(value: u256) Canonical {
    return fromWideCanonical(@as(u512, value));
}

pub fn toInteger(a: Canonical) u256 {
    return @intCast(toWide(a));
}

fn selectReduced(a: Reduced, b: Reduced, choose_b: u1) Reduced {
    const mask: u64 = 0 -% @as(u64, choose_b);
    var out: Reduced = undefined;

    inline for (0..limb_count) |i| {
        out.limbs[i] = (a.limbs[i] & ~mask) | (b.limbs[i] & mask);
    }
    return out;
}

fn toWide(a: anytype) u512 {
    const T = @TypeOf(a);
    comptime {
        if (!@hasDecl(T, "repr")) {
            @compileError("toWide expects an Fp25519 representation type");
        }
    }

    var value: u512 = 0;
    inline for (0..limb_count) |i| {
        value += @as(u512, a.limbs[i]) << (limb_bits * i);
    }
    return value;
}

fn fromWideReduced(value: u512) Reduced {
    const canonical = fromWideCanonical(value);
    return .{ .limbs = canonical.limbs };
}

fn fromWideCanonical(value: u512) Canonical {
    var x: u256 = @intCast(value % modulus_wide);
    var limbs: [limb_count]u64 = undefined;

    inline for (0..limb_count) |i| {
        limbs[i] = @intCast(x & limb_mask);
        x >>= limb_bits;
    }

    const out = Canonical{ .limbs = limbs };
    out.assertValid();
    return out;
}

fn bytesToU256(bytes: [32]u8) u256 {
    var value: u256 = 0;
    var i: usize = 32;
    while (i != 0) {
        i -= 1;
        value <<= 8;
        value |= @as(u256, bytes[i]);
    }
    return value;
}

fn u256ToBytes(value_: u256) [32]u8 {
    var value = value_;
    var out: [32]u8 = undefined;

    for (0..32) |i| {
        out[i] = @truncate(value);
        value >>= 8;
    }
    return out;
}

comptime {
    if (limb_count * limb_bits != 255) {
        @compileError("Fp25519 5x51 representation must cover 255 bits");
    }

    if (modulus != (@as(u256, 1) << 255) - 19) {
        @compileError("invalid Fp25519 modulus");
    }

    // Reduced + Reduced must fit in the declared Loose range.
    const max_reduced_limb = limbBound(.reduced) - 1;
    const max_raw_sum = max_reduced_limb + max_reduced_limb;
    if (max_raw_sum >= limbBound(.loose)) {
        @compileError("RawAdd output exceeds the Loose limb contract");
    }

    // The largest field-element product must fit in u512.
    const max_field_value: comptime_int =
        (@as(comptime_int, 1) << 255) - 1;
    const max_product = max_field_value * max_field_value;
    if (max_product >= (@as(comptime_int, 1) << 512)) {
        @compileError("u512 is too small for an Fp25519 product");
    }

    // Signature checks for the internal ring object.
    if (Zero.Source != Terminal or Zero.Target != Reduced) {
        @compileError("zero must have type 1 -> F");
    }
    if (Add.Source != ReducedPair or Add.Target != Reduced) {
        @compileError("add must have type F x F -> F");
    }
    if (Negate.Source != Reduced or Negate.Target != Reduced) {
        @compileError("neg must have type F -> F");
    }
    if (MultiplicativeIdentity.Source != Terminal or
        MultiplicativeIdentity.Target != Reduced)
    {
        @compileError("multiplicative identity must have type 1 -> F");
    }
    if (Multiply.Source != ReducedPair or Multiply.Target != Reduced) {
        @compileError("mul must have type F x F -> F");
    }
    if (Subtract.Source != ReducedPair or Subtract.Target != Reduced) {
        @compileError("derived subtraction has an invalid signature");
    }
    if (Square.Source != Reduced or Square.Target != Reduced) {
        @compileError("derived square has an invalid signature");
    }
}

test "canonical byte round trip" {
    const values = [_]u256{
        0,
        1,
        2,
        19,
        modulus - 2,
        modulus - 1,
    };

    for (values) |value| {
        const x = fromInteger(value);
        const encoded = toBytes(x);
        const decoded = try fromCanonicalBytes(encoded);
        try std.testing.expectEqual(value, toInteger(decoded));
    }
}

test "reject non-canonical encodings" {
    const p_bytes = u256ToBytes(modulus);
    try std.testing.expectError(error.NonCanonical, fromCanonicalBytes(p_bytes));

    var high_bit = [_]u8{0} ** 32;
    high_bit[31] = 0x80;
    try std.testing.expectError(error.NonCanonical, fromCanonicalBytes(high_bit));
}

test "categorical additive structure" {
    const a = asReduced(fromInteger(123456789));
    const b = asReduced(fromInteger(987654321));
    const c = asReduced(fromInteger(42424242));

    // Identity and inverse.
    try std.testing.expect(eql(add(a, zero()), a));
    try std.testing.expect(eql(add(zero(), a), a));
    try std.testing.expect(eql(add(a, neg(a)), zero()));

    // Commutativity and associativity.
    try std.testing.expect(eql(add(a, b), add(b, a)));
    try std.testing.expect(eql(add(add(a, b), c), add(a, add(b, c))));

    // Derived subtraction.
    try std.testing.expect(eql(sub(a, a), zero()));
    try std.testing.expect(eql(sub(a, b), add(a, neg(b))));
}

test "categorical multiplicative structure" {
    const a = asReduced(fromInteger(123456789));
    const b = asReduced(fromInteger(987654321));
    const c = asReduced(fromInteger(42424242));
    const unit = multiplicativeIdentity();

    try std.testing.expect(eql(mul(a, unit), a));
    try std.testing.expect(eql(mul(unit, a), a));
    try std.testing.expect(eql(mul(a, b), mul(b, a)));
    try std.testing.expect(eql(mul(mul(a, b), c), mul(a, mul(b, c))));

    // square = mul o diagonal.
    try std.testing.expect(eql(square(a), mul(a, a)));

    // Distributivity.
    try std.testing.expect(
        eql(mul(a, add(b, c)), add(mul(a, b), mul(a, c))),
    );
}

test "loose addition boundary is explicit" {
    const a = asReduced(fromInteger(modulus - 1));
    const loose = addLoose(a, a);
    loose.assertValid();
    try std.testing.expect(eql(reduceLoose(loose), sub(a, multiplicativeIdentity())));
}

test "multiplication agrees with wide reference" {
    const samples = [_]u256{
        0,
        1,
        2,
        19,
        123456789,
        (@as(u256, 1) << 200) + 12345,
        modulus - 1,
    };

    for (samples) |av| {
        for (samples) |bv| {
            const a = asReduced(fromInteger(av));
            const b = asReduced(fromInteger(bv));
            const got = toInteger(normalize(mul(a, b)));
            const expected: u256 = @intCast(
                (@as(u512, av) * @as(u512, bv)) % modulus_wide,
            );
            try std.testing.expectEqual(expected, got);
        }
    }
}

test "inverse" {
    const values = [_]u256{ 1, 2, 19, 123456789, modulus - 1 };
    const unit = multiplicativeIdentity();

    for (values) |value| {
        const x = asReduced(fromInteger(value));
        const inv = try invert(x);
        try std.testing.expect(eql(mul(x, inv), unit));
    }

    try std.testing.expectError(error.DivisionByZero, invert(zero()));
}
