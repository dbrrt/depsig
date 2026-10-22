const std = @import("std");
const support = @import("support.zig");

const sample_bom = @embedFile("../fixtures/sample-bom.json");
const sample_catalog = @embedFile("../fixtures/sample-catalog.json");

test "a range includes the introduced version and excludes the fixed version" {
    const app = try support.boot();
    defer app.close();
    try ok(app, "POST", "/v1/projects", support.operator, "{\"name\":\"payments\",\"version\":\"1\"}");
    const bom =
        \\{"bomFormat":"CycloneDX","specVersion":"1.6","components":[
        \\  {"name":"left-pad","version":"1.1.0","purl":"pkg:npm/left-pad@1.1.0"},
        \\  {"name":"left-pad","version":"1.2.0","purl":"pkg:npm/left-pad@1.2.0"}
        \\]}
    ;
    try ok(app, "PUT", "/v1/projects/payments/versions/1/bom", support.operator, bom);
    const catalog =
        \\{"vulnerabilities":[{
        \\  "id":"CVE-2024-1000",
        \\  "score":9.0,
        \\  "affected":[{"purl":"pkg:npm/left-pad","ranges":[{"introduced":"1.0.0","fixed":"1.2.0"}]}]
        \\}]}
    ;
    try ok(app, "PUT", "/v1/catalog", support.operator, catalog);
    const findings = try support.call(app, "GET", "/v1/projects/payments/versions/1/findings", support.operator, "");
    defer support.free(findings);
    try std.testing.expectEqual(@as(u16, 200), findings.status);
    try std.testing.expect(std.mem.indexOf(u8, findings.body, "pkg:npm/left-pad@1.1.0") != null);
    try std.testing.expect(std.mem.indexOf(u8, findings.body, "pkg:npm/left-pad@1.2.0") == null);
    try std.testing.expect(std.mem.indexOf(u8, findings.body, "\"severity\":\"critical\"") != null);
    try std.testing.expectEqual(@as(usize, 1), std.mem.count(u8, findings.body, "\"vulnerability_id\""));
}

test "a cpe matches the exact string only" {
    const app = try support.boot();
    defer app.close();
    try ok(app, "POST", "/v1/projects", support.operator, "{\"name\":\"widgets\",\"version\":\"1\"}");
    const bom =
        \\{"bomFormat":"CycloneDX","specVersion":"1.5","components":[
        \\  {"name":"widget","version":"1","cpe":"cpe:2.3:a:example:widget:1:*:*:*:*:*:*:*"},
        \\  {"name":"widget","version":"2","cpe":"cpe:2.3:a:example:widget:*:*:*:*:*:*:*:*"}
        \\]}
    ;
    try ok(app, "PUT", "/v1/projects/widgets/versions/1/bom", support.operator, bom);
    const catalog =
        \\{"vulnerabilities":[{
        \\  "id":"CVE-2024-2000",
        \\  "severity":"medium",
        \\  "cpes":["cpe:2.3:a:example:widget:1:*:*:*:*:*:*:*"]
        \\}]}
    ;
    try ok(app, "PUT", "/v1/catalog", support.operator, catalog);
    const findings = try support.call(app, "GET", "/v1/projects/widgets/versions/1/findings", support.operator, "");
    defer support.free(findings);
    try std.testing.expectEqual(@as(usize, 1), std.mem.count(u8, findings.body, "\"vulnerability_id\""));
    try std.testing.expect(std.mem.indexOf(u8, findings.body, "\"severity\":\"medium\"") != null);
    try std.testing.expect(std.mem.indexOf(u8, findings.body, "\\u001f1\"") != null);
    try std.testing.expect(std.mem.indexOf(u8, findings.body, "\\u001f2\"") == null);
}

test "a component that leaves and returns starts an unset finding" {
    const app = try support.boot();
    defer app.close();
    try ok(app, "POST", "/v1/projects", support.operator, "{\"name\":\"payments\",\"version\":\"1\"}");
    try ok(app, "PUT", "/v1/projects/payments/versions/1/bom", support.operator, sample_bom);
    try ok(app, "PUT", "/v1/catalog", support.operator, sample_catalog);

    const first_id = blk: {
        const findings = try support.call(app, "GET", "/v1/projects/payments/versions/1/findings", support.operator, "");
        defer support.free(findings);
        const id = try findingId(findings.body);
        break :blk try std.testing.allocator.dupe(u8, id);
    };
    defer std.testing.allocator.free(first_id);

    var triage_buf: [96]u8 = undefined;
    const triage_path = std.fmt.bufPrint(&triage_buf, "/v1/findings/{s}/triage", .{first_id}) catch unreachable;
    try ok(app, "POST", triage_path, support.operator, "{\"state\":\"in_triage\"}");

    const gone =
        \\{"bomFormat":"CycloneDX","specVersion":"1.6","components":[{"name":"other","version":"1","purl":"pkg:npm/other@1"}]}
    ;
    try ok(app, "PUT", "/v1/projects/payments/versions/1/bom", support.operator, gone);
    const empty = try support.call(app, "GET", "/v1/projects/payments/versions/1/findings", support.operator, "");
    defer support.free(empty);
    try std.testing.expectEqualStrings("{\"findings\":[]}", empty.body);

    try ok(app, "PUT", "/v1/projects/payments/versions/1/bom", support.operator, sample_bom);
    const returned = try support.call(app, "GET", "/v1/projects/payments/versions/1/findings", support.operator, "");
    defer support.free(returned);
    try std.testing.expect(std.mem.indexOf(u8, returned.body, "\"state\":\"unset\"") != null);
    const new_id = try findingId(returned.body);
    var history_buf: [96]u8 = undefined;
    const history_path = std.fmt.bufPrint(&history_buf, "/v1/findings/{s}/history", .{new_id}) catch unreachable;
    const history = try support.call(app, "GET", history_path, support.operator, "");
    defer support.free(history);
    try std.testing.expectEqualStrings("{\"history\":[]}", history.body);
}

fn ok(app: *@import("depsig").app.App, method: []const u8, path: []const u8, token: []const u8, body: []const u8) !void {
    const res = try support.call(app, method, path, token, body);
    defer support.free(res);
    if (res.status >= 300) {
        std.debug.print("{s} {s} -> {d} {s}\n", .{ method, path, res.status, res.body });
        return error.RequestFailed;
    }
}

fn findingId(body: []const u8) ![]const u8 {
    const marker = "\"id\":";
    const start = std.mem.indexOf(u8, body, marker) orelse return error.MissingId;
    const rest = body[start + marker.len ..];
    const end = std.mem.indexOfAny(u8, rest, ",}") orelse return error.MissingId;
    return rest[0..end];
}
