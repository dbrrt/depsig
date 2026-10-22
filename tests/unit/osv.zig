const std = @import("std");
const depsig = @import("depsig");
const model = depsig.model;
const osv = depsig.osv;

fn arena() std.heap.ArenaAllocator {
    return .init(std.testing.allocator);
}

const minimist = model.Component{
    .identity = "purl:pkg:npm/minimist@0.0.8",
    .group = null,
    .name = "minimist",
    .version = "0.0.8",
    .purl = "pkg:npm/minimist@0.0.8",
    .package_purl = "pkg:npm/minimist",
    .match_version = "0.0.8",
    .cpe = null,
    .internal = false,
};

const scoped = model.Component{
    .identity = "purl:pkg:npm/@babel/core@8.0.0",
    .group = "@babel",
    .name = "core",
    .version = "8.0.0",
    .purl = "pkg:npm/%40babel/core@8.0.0",
    .package_purl = "pkg:npm/@babel/core",
    .match_version = "8.0.0",
    .cpe = null,
    .internal = false,
};

const hidden = model.Component{
    .identity = "purl:pkg:npm/secret@1.0.0",
    .group = null,
    .name = "secret",
    .version = "1.0.0",
    .purl = "pkg:npm/secret@1.0.0",
    .package_purl = "pkg:npm/secret",
    .match_version = "1.0.0",
    .cpe = null,
    .internal = true,
};

const plain = model.Component{
    .identity = "gnv:\x1fplain\x1f1",
    .group = null,
    .name = "plain",
    .version = "1",
    .purl = null,
    .package_purl = null,
    .match_version = "1",
    .cpe = null,
    .internal = false,
};

const batch =
    \\{"results":[{"vulns":[{"id":"GHSA-vh95-rmgr-6w4m","modified":"2024-01-01T00:00:00Z"}]},{"vulns":[]}]}
;

const advisory =
    \\{"id":"GHSA-vh95-rmgr-6w4m","aliases":["CVE-2020-7598"],"database_specific":{"severity":"MODERATE"},"affected":[{"package":{"ecosystem":"npm","name":"minimist","purl":"pkg:npm/minimist"},"ranges":[{"type":"SEMVER","events":[{"introduced":"0"},{"fixed":"0.2.1"}]}]}]}
;

test "OSV query skips internal components and components without a package url" {
    var a = arena();
    defer a.deinit();
    const body = try osv.queryDocument(a.allocator(), &.{ minimist, hidden, plain, scoped, minimist });
    try std.testing.expect(std.mem.indexOf(u8, body, "pkg:npm/minimist") != null);
    try std.testing.expect(std.mem.indexOf(u8, body, "pkg:npm/@babel/core") != null);
    try std.testing.expect(std.mem.indexOf(u8, body, "secret") == null);
    try std.testing.expect(std.mem.indexOf(u8, body, "plain") == null);
    try std.testing.expectEqual(@as(usize, 2), std.mem.count(u8, body, "\"purl\""));
}

test "an OSV advisory becomes a catalog finding for the queried version" {
    var a = arena();
    defer a.deinit();
    const catalog_text = try osv.catalogFromBatch(a.allocator(), &.{ minimist, scoped }, batch, &.{advisory});
    const parsed = try depsig.catalog_doc.parse(a.allocator(), catalog_text);
    const records = switch (parsed) {
        .ok => |records| records,
        .invalid => |message| {
            std.debug.print("{s}\n{s}\n", .{ message, catalog_text });
            return error.UnexpectedInvalid;
        },
    };
    const vulns = try depsig.catalog.merge(a.allocator(), records);
    try std.testing.expectEqual(@as(usize, 1), vulns.len);
    try std.testing.expectEqualStrings("CVE-2020-7598", vulns[0].id);
    try std.testing.expectEqual(depsig.types.Severity.medium, vulns[0].severity);
    const desired = try depsig.analysis.match(a.allocator(), &.{ minimist, scoped }, vulns);
    try std.testing.expectEqual(@as(usize, 1), desired.len);
    try std.testing.expectEqualStrings(minimist.identity, desired[0].component_identity);
}
