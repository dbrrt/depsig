const std = @import("std");
const identity = @import("depsig").identity;

fn arena() std.heap.ArenaAllocator {
    return .init(std.testing.allocator);
}

test "canonical npm package url drops qualifiers and subpath" {
    var a = arena();
    defer a.deinit();
    const parsed = try identity.parsePurl(a.allocator(), "pkg:npm/left-pad@1.0.0?foo=bar#src", null);
    try std.testing.expectEqualStrings("pkg:npm/left-pad@1.0.0", parsed.canonical);
    try std.testing.expectEqualStrings("pkg:npm/left-pad", parsed.package_purl);
    try std.testing.expectEqualStrings("1.0.0", parsed.version);
}

test "maven namespace keeps every segment except the name" {
    var a = arena();
    defer a.deinit();
    const parsed = try identity.parsePurl(a.allocator(), "pkg:Maven/org.apache.xmlgraphics/batik-anim@1.9.1", null);
    try std.testing.expectEqualStrings("pkg:maven/org.apache.xmlgraphics/batik-anim@1.9.1", parsed.canonical);
}

test "gnv identity uses a unit separator and allows an empty group" {
    var a = arena();
    defer a.deinit();
    const id = try identity.gnvIdentity(a.allocator(), "", "lib", "1");
    try std.testing.expectEqualStrings("gnv:\x1flib\x1f1", id);
}

test "catalog package url rejects a version and keeps a scoped name" {
    var a = arena();
    defer a.deinit();
    try std.testing.expectError(error.InvalidPurl, identity.parsePackagePurl(a.allocator(), "pkg:npm/left-pad@1.0.0"));
    try std.testing.expectError(error.InvalidPurl, identity.parsePackagePurl(a.allocator(), "pkg:npm/@babel/core@8.0.0"));
    const scoped = try identity.parsePackagePurl(a.allocator(), "pkg:npm/%40babel/core");
    try std.testing.expectEqualStrings("pkg:npm/@babel/core", scoped);
}
