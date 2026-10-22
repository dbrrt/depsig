const std = @import("std");
const support = @import("support.zig");

test "revoking the last operator is refused and a revoked token cannot call the api" {
    const app = try support.boot();
    defer app.close();

    const pipe = try support.call(app, "POST", "/v1/credentials", support.operator, "{\"role\":\"pipeline\"}");
    defer support.free(pipe);
    try std.testing.expectEqual(@as(u16, 201), pipe.status);
    const pipe_token = try between(pipe.body, "\"token\":\"", "\"");
    const pipe_id = try between(pipe.body, "\"id\":", ",");

    var pipe_revoke: [64]u8 = undefined;
    const pipe_path = std.fmt.bufPrint(&pipe_revoke, "/v1/credentials/{s}", .{pipe_id}) catch unreachable;
    const pipe_refused = try support.call(app, "DELETE", pipe_path, pipe_token, "");
    defer support.free(pipe_refused);
    try std.testing.expectEqual(@as(u16, 403), pipe_refused.status);

    const created = try support.call(app, "POST", "/v1/credentials", support.operator, "{\"role\":\"operator\"}");
    defer support.free(created);
    const operator_token = try between(created.body, "\"token\":\"", "\"");
    const operator_id = try between(created.body, "\"id\":", ",");

    const revoked = try support.call(app, "DELETE", "/v1/credentials/1", support.operator, "");
    defer support.free(revoked);
    try std.testing.expectEqual(@as(u16, 200), revoked.status);
    try std.testing.expectEqualStrings("{\"revoked\":true}", revoked.body);

    const denied = try support.call(app, "GET", "/v1/projects", support.operator, "");
    defer support.free(denied);
    try std.testing.expectEqual(@as(u16, 401), denied.status);

    var last_path_buf: [64]u8 = undefined;
    const last_path = std.fmt.bufPrint(&last_path_buf, "/v1/credentials/{s}", .{operator_id}) catch unreachable;
    const last = try support.call(app, "DELETE", last_path, operator_token, "");
    defer support.free(last);
    try std.testing.expectEqual(@as(u16, 409), last.status);

    const still = try support.call(app, "GET", "/v1/projects", operator_token, "");
    defer support.free(still);
    try std.testing.expectEqual(@as(u16, 200), still.status);
}

fn between(body: []const u8, start_mark: []const u8, end_mark: []const u8) ![]const u8 {
    const start = (std.mem.indexOf(u8, body, start_mark) orelse return error.Missing) + start_mark.len;
    const rest = body[start..];
    const end = std.mem.indexOf(u8, rest, end_mark) orelse return error.Missing;
    return rest[0..end];
}
