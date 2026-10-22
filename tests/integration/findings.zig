const std = @import("std");
const support = @import("support.zig");

const sample_bom = @embedFile("../fixtures/sample-bom.json");
const sample_catalog = @embedFile("../fixtures/sample-catalog.json");

test "a catalog record produces one finding and a second analysis does not change it" {
    const app = try support.boot();
    defer app.close();
    const created = try support.call(app, "POST", "/v1/projects", support.operator, "{\"name\":\"payments\",\"version\":\"1.4.0\"}");
    defer support.free(created);
    const published = try support.call(app, "PUT", "/v1/projects/payments/versions/1.4.0/bom", support.operator, sample_bom);
    defer support.free(published);

    const loaded = try support.call(app, "PUT", "/v1/catalog", support.operator, sample_catalog);
    defer support.free(loaded);
    try std.testing.expectEqual(@as(u16, 200), loaded.status);

    const first = try support.call(app, "GET", "/v1/projects/payments/versions/1.4.0/findings", support.operator, "");
    defer support.free(first);
    try std.testing.expect(std.mem.indexOf(u8, first.body, "CVE-2024-0001") != null);
    try std.testing.expect(std.mem.indexOf(u8, first.body, "\"severity\":\"high\"") != null);
    try std.testing.expectEqual(@as(usize, 1), std.mem.count(u8, first.body, "\"vulnerability_id\""));

    const again = try support.call(app, "POST", "/v1/analysis", support.operator, "");
    defer support.free(again);
    const second = try support.call(app, "GET", "/v1/projects/payments/versions/1.4.0/findings", support.operator, "");
    defer support.free(second);
    try std.testing.expectEqualStrings(first.body, second.body);
}

test "a component without a package url or cpe produces no finding" {
    const app = try support.boot();
    defer app.close();
    _ = try must(app, "POST", "/v1/projects", support.operator, "{\"name\":\"lib\",\"version\":\"1\"}");
    const bom =
        \\{"bomFormat":"CycloneDX","specVersion":"1.6","components":[{"name":"plain","version":"1"}]}
    ;
    _ = try must(app, "PUT", "/v1/projects/lib/versions/1/bom", support.operator, bom);
    _ = try must(app, "PUT", "/v1/catalog", support.operator, sample_catalog);
    const findings = try support.call(app, "GET", "/v1/projects/lib/versions/1/findings", support.operator, "");
    defer support.free(findings);
    try std.testing.expectEqualStrings("{\"findings\":[]}", findings.body);
}

test "two records that share an alias are one finding" {
    const app = try support.boot();
    defer app.close();
    _ = try must(app, "POST", "/v1/projects", support.operator, "{\"name\":\"payments\",\"version\":\"1\"}");
    _ = try must(app, "PUT", "/v1/projects/payments/versions/1/bom", support.operator, sample_bom);
    const catalog =
        \\{"vulnerabilities":[
        \\  {"id":"GHSA-aaaa-bbbb-cccc","aliases":["CVE-2024-0001"],"score":7.5,"affected":[{"purl":"pkg:npm/left-pad","versions":["1.0.0"]}]},
        \\  {"id":"CVE-2024-0001","severity":"low","affected":[{"purl":"pkg:npm/left-pad","versions":["1.0.0"]}]}
        \\]}
    ;
    _ = try must(app, "PUT", "/v1/catalog", support.operator, catalog);
    const findings = try support.call(app, "GET", "/v1/projects/payments/versions/1/findings", support.operator, "");
    defer support.free(findings);
    try std.testing.expectEqual(@as(usize, 1), std.mem.count(u8, findings.body, "\"vulnerability_id\""));
}

fn must(app: *@import("depsig").app.App, method: []const u8, path: []const u8, token: []const u8, body: []const u8) !void {
    const res = try support.call(app, method, path, token, body);
    defer support.free(res);
    if (res.status >= 300) {
        std.debug.print("{s} {s} -> {d} {s}\n", .{ method, path, res.status, res.body });
        return error.RequestFailed;
    }
}
