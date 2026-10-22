const std = @import("std");
const support = @import("support.zig");

test "a pipeline credential cannot pull OSV advisories" {
    const app = try support.boot();
    defer app.close();
    const pipe = try support.call(app, "POST", "/v1/credentials", support.operator, "{\"role\":\"pipeline\"}");
    defer support.free(pipe);
    const token = try between(pipe.body, "\"token\":\"", "\"");
    const denied = try support.call(app, "POST", "/v1/sources/osv", token, "");
    defer support.free(denied);
    try std.testing.expectEqual(@as(u16, 403), denied.status);
}

fn between(body: []const u8, start: []const u8, end: []const u8) ![]const u8 {
    const from = std.mem.indexOf(u8, body, start) orelse return error.Missing;
    const rest = body[from + start.len ..];
    const to = std.mem.indexOf(u8, rest, end) orelse return error.Missing;
    return rest[0..to];
}
