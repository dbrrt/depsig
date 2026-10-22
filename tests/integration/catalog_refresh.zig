const std = @import("std");
const support = @import("support.zig");

const sample_bom = @embedFile("../fixtures/sample-bom.json");
const sample_catalog = @embedFile("../fixtures/sample-catalog.json");
const unsupported = @embedFile("../fixtures/unsupported-catalog.json");

test "catalog refresh adds and drops findings without a new bill of materials" {
    const app = try support.boot();
    defer app.close();
    _ = try must(app, "POST", "/v1/projects", support.operator, "{\"name\":\"payments\",\"version\":\"1.4.0\"}");
    _ = try must(app, "PUT", "/v1/projects/payments/versions/1.4.0/bom", support.operator, sample_bom);

    const empty = try support.call(app, "GET", "/v1/projects/payments/versions/1.4.0/findings", support.operator, "");
    defer support.free(empty);
    try std.testing.expectEqualStrings("{\"findings\":[]}", empty.body);

    _ = try must(app, "PUT", "/v1/catalog", support.operator, sample_catalog);
    const added = try support.call(app, "GET", "/v1/projects/payments/versions/1.4.0/findings", support.operator, "");
    defer support.free(added);
    try std.testing.expect(std.mem.indexOf(u8, added.body, "CVE-2024-0001") != null);

    const id = try findingId(added.body);
    var triage_buf: [96]u8 = undefined;
    const triage_path = std.fmt.bufPrint(&triage_buf, "/v1/findings/{s}/triage", .{id}) catch unreachable;
    _ = try must(app, "POST", triage_path, support.operator, "{\"state\":\"in_triage\"}");

    const other =
        \\{"vulnerabilities":[
        \\  {"id":"GHSA-aaaa-bbbb-cccc","aliases":["CVE-2024-0001"],"score":7.5,"affected":[{"purl":"pkg:npm/left-pad","versions":["1.0.0"]}]},
        \\  {"id":"CVE-2099-1","score":9.1,"affected":[{"purl":"pkg:npm/unrelated","versions":["1.0.0"]}]}
        \\]}
    ;
    _ = try must(app, "PUT", "/v1/catalog", support.operator, other);
    const kept = try support.call(app, "GET", "/v1/projects/payments/versions/1.4.0/findings", support.operator, "");
    defer support.free(kept);
    try std.testing.expect(std.mem.indexOf(u8, kept.body, "\"state\":\"in_triage\"") != null);
    try std.testing.expectEqual(@as(usize, 1), std.mem.count(u8, kept.body, "\"vulnerability_id\""));

    const refused = try support.call(app, "PUT", "/v1/catalog", support.operator, unsupported);
    defer support.free(refused);
    try std.testing.expectEqual(@as(u16, 422), refused.status);
    const unchanged = try support.call(app, "GET", "/v1/projects/payments/versions/1.4.0/findings", support.operator, "");
    defer support.free(unchanged);
    try std.testing.expectEqualStrings(kept.body, unchanged.body);

    _ = try must(app, "PUT", "/v1/catalog", support.operator, "{\"vulnerabilities\":[]}");
    const dropped = try support.call(app, "GET", "/v1/projects/payments/versions/1.4.0/findings", support.operator, "");
    defer support.free(dropped);
    try std.testing.expectEqualStrings("{\"findings\":[]}", dropped.body);
}

fn findingId(body: []const u8) ![]const u8 {
    const marker = "\"id\":";
    const start = std.mem.indexOf(u8, body, marker) orelse return error.MissingId;
    const rest = body[start + marker.len ..];
    const end = std.mem.indexOfAny(u8, rest, ",}") orelse return error.MissingId;
    return rest[0..end];
}

fn must(app: *@import("depsig").app.App, method: []const u8, path: []const u8, token: []const u8, body: []const u8) !void {
    const res = try support.call(app, method, path, token, body);
    defer support.free(res);
    if (res.status >= 300) {
        std.debug.print("{s} {s} -> {d} {s}\n", .{ method, path, res.status, res.body });
        return error.RequestFailed;
    }
}
