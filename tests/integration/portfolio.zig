const std = @import("std");
const support = @import("support.zig");

const sample_bom = @embedFile("../fixtures/sample-bom.json");
const invalid_bom = @embedFile("../fixtures/invalid-bom.json");

const three = 
    \\{"bomFormat":"CycloneDX","specVersion":"1.6","components":[
    \\  {"name":"a","version":"1","purl":"pkg:npm/a@1"},
    \\  {"name":"b","version":"2","group":"g"},
    \\  {"name":"a","version":"1","purl":"pkg:npm/a@1"}
    \\]}
;

test "publish replace and refuse an invalid bill of materials" {
    const app = try support.boot();
    defer app.close();

    const denied = try support.call(app, "GET", "/v1/projects", null, "");
    defer support.free(denied);
    try std.testing.expectEqual(@as(u16, 401), denied.status);
    try std.testing.expect(std.mem.indexOf(u8, denied.body, "payments") == null);

    const created = try support.call(app, "POST", "/v1/projects", support.operator,
        \\{"name":"payments","version":"1.4.0"}
    );
    defer support.free(created);
    try std.testing.expectEqual(@as(u16, 201), created.status);

    const published = try support.call(app, "PUT", "/v1/projects/payments/versions/1.4.0/bom", support.operator, three);
    defer support.free(published);
    try std.testing.expectEqual(@as(u16, 200), published.status);

    const listed = try support.call(app, "GET", "/v1/projects/payments/versions/1.4.0/components", support.operator, "");
    defer support.free(listed);
    try std.testing.expect(std.mem.indexOf(u8, listed.body, "pkg:npm/a@1") != null);
    try std.testing.expect(std.mem.indexOf(u8, listed.body, "\"name\":\"b\"") != null);
    try std.testing.expectEqual(@as(usize, 1), std.mem.count(u8, listed.body, "\"name\":\"a\""));

    const replaced = try support.call(app, "PUT", "/v1/projects/payments/versions/1.4.0/bom", support.operator, sample_bom);
    defer support.free(replaced);
    try std.testing.expectEqual(@as(u16, 200), replaced.status);
    const after = try support.call(app, "GET", "/v1/projects/payments/versions/1.4.0/components", support.operator, "");
    defer support.free(after);
    try std.testing.expect(std.mem.indexOf(u8, after.body, "left-pad") != null);
    try std.testing.expect(std.mem.indexOf(u8, after.body, "\"name\":\"b\"") == null);

    const from_manifest = try support.call(app, "PUT", "/v1/projects/payments/versions/1.4.0/bom", support.operator,
        \\{"name":"app","dependencies":{"left-pad":"^1.0.0","local":"workspace:*"}}
    );
    defer support.free(from_manifest);
    try std.testing.expectEqual(@as(u16, 200), from_manifest.status);
    try std.testing.expect(std.mem.indexOf(u8, from_manifest.body, "\"components\":1") != null);

    const rejected = try support.call(app, "PUT", "/v1/projects/payments/versions/1.4.0/bom", support.operator, invalid_bom);
    defer support.free(rejected);
    try std.testing.expectEqual(@as(u16, 422), rejected.status);
    const still = try support.call(app, "GET", "/v1/projects/payments/versions/1.4.0/components", support.operator, "");
    defer support.free(still);
    try std.testing.expect(std.mem.indexOf(u8, still.body, "left-pad") != null);

    const pipe = try support.call(app, "POST", "/v1/credentials", support.operator, "{\"role\":\"pipeline\"}");
    defer support.free(pipe);
    try std.testing.expectEqual(@as(u16, 201), pipe.status);
    const token = try tokenOf(pipe.body);
    const by_pipe = try support.call(app, "PUT", "/v1/projects/payments/versions/1.4.0/bom", token, sample_bom);
    defer support.free(by_pipe);
    try std.testing.expectEqual(@as(u16, 200), by_pipe.status);
    const read_pipe = try support.call(app, "GET", "/v1/projects/payments/versions/1.4.0/components", token, "");
    defer support.free(read_pipe);
    try std.testing.expectEqual(@as(u16, 200), read_pipe.status);
}

fn tokenOf(body: []const u8) ![]const u8 {
    const start = std.mem.indexOf(u8, body, "\"token\":\"") orelse return error.MissingToken;
    const rest = body[start + 9 ..];
    const end = std.mem.indexOfScalar(u8, rest, '"') orelse return error.MissingToken;
    return rest[0..end];
}
