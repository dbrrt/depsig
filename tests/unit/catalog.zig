const std = @import("std");
const types = @import("depsig").types;
const catalog = @import("depsig").catalog;
const model = @import("depsig").model;

fn arena() std.heap.ArenaAllocator {
    return .init(std.testing.allocator);
}

test "alias merge prefers the smallest CVE id and a score over a label" {
    var a = arena();
    defer a.deinit();
    const records = [_]model.RawAdvisory{
        .{
            .id = "GHSA-aaaa-bbbb-cccc",
            .aliases = &.{"CVE-2024-0001"},
            .label = .low,
            .score = 7.5,
            .affected = &.{},
            .cpes = &.{},
        },
        .{
            .id = "CVE-2024-0001",
            .aliases = &.{},
            .label = .low,
            .score = null,
            .affected = &.{},
            .cpes = &.{},
        },
    };
    const merged = try catalog.merge(a.allocator(), &records);
    try std.testing.expectEqual(@as(usize, 1), merged.len);
    try std.testing.expectEqualStrings("CVE-2024-0001", merged[0].id);
    try std.testing.expectEqual(types.Severity.high, merged[0].severity);
    try std.testing.expectEqualStrings("GHSA-aaaa-bbbb-cccc", merged[0].aliases[0]);
}

test "score bands" {
    try std.testing.expectEqual(types.Severity.critical, types.Severity.fromScore(9.0));
    try std.testing.expectEqual(types.Severity.high, types.Severity.fromScore(7.0));
    try std.testing.expectEqual(types.Severity.high, types.Severity.fromScore(8.9));
    try std.testing.expectEqual(types.Severity.medium, types.Severity.fromScore(4.0));
    try std.testing.expectEqual(types.Severity.low, types.Severity.fromScore(0.1));
    try std.testing.expectEqual(types.Severity.unrated, types.Severity.fromScore(0));
}
