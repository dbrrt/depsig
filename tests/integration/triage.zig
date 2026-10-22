const std = @import("std");
const support = @import("support.zig");

const sample_bom = @embedFile("../fixtures/sample-bom.json");
const sample_catalog = @embedFile("../fixtures/sample-catalog.json");

test "triage survives republish and a pipeline cannot change it" {
    const app = try support.boot();
    defer app.close();
    _ = try must(app, "POST", "/v1/projects", support.operator, "{\"name\":\"payments\",\"version\":\"1.4.0\"}");
    _ = try must(app, "PUT", "/v1/projects/payments/versions/1.4.0/bom", support.operator, sample_bom);
    _ = try must(app, "PUT", "/v1/catalog", support.operator, sample_catalog);
    const findings = try support.call(app, "GET", "/v1/projects/payments/versions/1.4.0/findings", support.operator, "");
    defer support.free(findings);
    const id = try findingId(findings.body);
    var triage_buf: [96]u8 = undefined;
    const triage_path = std.fmt.bufPrint(&triage_buf, "/v1/findings/{s}/triage", .{id}) catch unreachable;
    var history_buf: [96]u8 = undefined;
    const history_path = std.fmt.bufPrint(&history_buf, "/v1/findings/{s}/history", .{id}) catch unreachable;

    const missing = try support.call(app, "POST", triage_path, support.operator, "{\"state\":\"not_affected\"}");
    defer support.free(missing);
    try std.testing.expectEqual(@as(u16, 422), missing.status);

    const triaged = try support.call(app, "POST", triage_path, support.operator, "{\"state\":\"not_affected\",\"justification\":\"code_not_present\"}");
    defer support.free(triaged);
    try std.testing.expectEqual(@as(u16, 200), triaged.status);
    try std.testing.expect(std.mem.indexOf(u8, triaged.body, "\"state\":\"not_affected\"") != null);

    _ = try must(app, "PUT", "/v1/projects/payments/versions/1.4.0/bom", support.operator, sample_bom);
    const again = try support.call(app, "GET", "/v1/projects/payments/versions/1.4.0/findings", support.operator, "");
    defer support.free(again);
    try std.testing.expect(std.mem.indexOf(u8, again.body, "\"state\":\"not_affected\"") != null);
    try std.testing.expect(std.mem.indexOf(u8, again.body, "code_not_present") != null);

    const history = try support.call(app, "GET", history_path, support.operator, "");
    defer support.free(history);
    try std.testing.expect(std.mem.indexOf(u8, history.body, "\"from_state\":\"unset\"") != null);
    try std.testing.expect(std.mem.indexOf(u8, history.body, "\"to_state\":\"not_affected\"") != null);

    const pipe = try support.call(app, "POST", "/v1/credentials", support.operator, "{\"role\":\"pipeline\"}");
    defer support.free(pipe);
    const token = try between(pipe.body, "\"token\":\"", "\"");
    const refused = try support.call(app, "POST", triage_path, token, "{\"state\":\"resolved\"}");
    defer support.free(refused);
    try std.testing.expectEqual(@as(u16, 403), refused.status);
    const still = try support.call(app, "GET", history_path, support.operator, "");
    defer support.free(still);
    try std.testing.expectEqualStrings(history.body, still.body);

    const dropped = 
        \\{"bomFormat":"CycloneDX","specVersion":"1.6","components":[{"name":"other","version":"1","purl":"pkg:npm/other@1"}]}
    ;
    _ = try must(app, "PUT", "/v1/projects/payments/versions/1.4.0/bom", support.operator, dropped);
    const gone = try support.call(app, "GET", "/v1/projects/payments/versions/1.4.0/findings", support.operator, "");
    defer support.free(gone);
    try std.testing.expectEqualStrings("{\"findings\":[]}", gone.body);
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
    if (res.status >= 300) return error.RequestFailed;
}

fn between(body: []const u8, start_mark: []const u8, end_mark: []const u8) ![]const u8 {
    const start = (std.mem.indexOf(u8, body, start_mark) orelse return error.Missing) + start_mark.len;
    const rest = body[start..];
    const end = std.mem.indexOf(u8, rest, end_mark) orelse return error.Missing;
    return rest[0..end];
}
