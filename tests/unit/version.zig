const std = @import("std");
const version = @import("depsig").version;

test "pre-release is less than the release and build metadata is ignored" {
    const pre = version.parse("1.0.0-rc.1").?;
    const rel = version.parse("1.0.0+build.7").?;
    const same = version.parse("1.0.0").?;
    try std.testing.expectEqual(std.math.Order.lt, version.order(pre, rel));
    try std.testing.expectEqual(std.math.Order.eq, version.order(rel, same));
}

test "numeric prerelease identifiers compare numerically and are less than words" {
    const a = version.parse("1.0.0-alpha").?;
    const b = version.parse("1.0.0-alpha.1").?;
    const c = version.parse("1.0.0-alpha.beta").?;
    const d = version.parse("1.0.0-beta.2").?;
    const e = version.parse("1.0.0-beta.11").?;
    try std.testing.expectEqual(std.math.Order.lt, version.order(a, b));
    try std.testing.expectEqual(std.math.Order.lt, version.order(b, c));
    try std.testing.expectEqual(std.math.Order.lt, version.order(d, e));
}

test "introduced is inclusive and fixed is exclusive" {
    try std.testing.expect(version.inRange("1.0.0", "1.0.0", "1.2.0"));
    try std.testing.expect(version.inRange("1.1.0", "1.0.0", "1.2.0"));
    try std.testing.expect(!version.inRange("1.2.0", "1.0.0", "1.2.0"));
    try std.testing.expect(version.inRange("0.1.0", null, "1.0.0"));
    try std.testing.expect(version.inRange("9.0.0", "1.0.0", null));
    try std.testing.expect(!version.inRange("not-semver", "0.0.0", null));
}

test "a version that is not major.minor.patch does not parse" {
    try std.testing.expect(version.parse("1.0") == null);
    try std.testing.expect(version.parse("not-a-version") == null);
}
