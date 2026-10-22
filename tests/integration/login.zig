const std = @import("std");
const support = @import("support.zig");

test "login stores the token in a cookie and opens the dashboard" {
    const app = try support.boot();
    defer app.close();

    const page = try support.call(app, "GET", "/login", null, "");
    defer support.free(page);
    try std.testing.expectEqual(@as(u16, 200), page.status);
    try std.testing.expect(page.html);
    try std.testing.expect(std.mem.indexOf(u8, page.body, "action=\"/login\"") != null);
    try std.testing.expect(page.set_cookie == null);

    const denied = try support.call(app, "POST", "/login", null, "token=not-a-credential");
    defer support.free(denied);
    try std.testing.expectEqual(@as(u16, 200), denied.status);
    try std.testing.expect(std.mem.indexOf(u8, denied.body, "credential required") != null);
    try std.testing.expect(denied.set_cookie == null);

    const signed = try support.call(app, "POST", "/login", null, "token=operator-token");
    defer support.free(signed);
    try std.testing.expectEqual(@as(u16, 303), signed.status);
    try std.testing.expectEqualStrings("/dashboard", signed.location.?);
    try std.testing.expect(std.mem.indexOf(u8, signed.set_cookie.?, "depsig_token=operator-token") != null);
    try std.testing.expect(std.mem.indexOf(u8, signed.set_cookie.?, "HttpOnly") != null);

    _ = try must(app, "POST", "/v1/projects", support.operator, "{\"name\":\"payments\",\"version\":\"1.4.0\"}");
    const home = try support.call(app, "GET", "/dashboard", support.operator, "");
    defer support.free(home);
    try std.testing.expectEqual(@as(u16, 200), home.status);
    try std.testing.expect(home.html);
    try std.testing.expect(std.mem.indexOf(u8, home.body, "payments") != null);
    try std.testing.expect(std.mem.indexOf(u8, home.body, "1.4.0") != null);
    try std.testing.expect(std.mem.indexOf(u8, home.body, "Signed in as operator") != null);

    const anonymous = try support.call(app, "GET", "/dashboard", null, "");
    defer support.free(anonymous);
    try std.testing.expectEqual(@as(u16, 303), anonymous.status);
    try std.testing.expectEqualStrings("/login", anonymous.location.?);

    const out = try support.call(app, "GET", "/logout", support.operator, "");
    defer support.free(out);
    try std.testing.expectEqual(@as(u16, 303), out.status);
    try std.testing.expectEqualStrings("/login", out.location.?);
    try std.testing.expect(std.mem.indexOf(u8, out.set_cookie.?, "Max-Age=0") != null);

    const api = try support.call(app, "GET", "/v1/projects", null, "");
    defer support.free(api);
    try std.testing.expectEqual(@as(u16, 401), api.status);
}

test "temporary password test signs in as the operator" {
    const app = try support.boot();
    defer app.close();

    const page = try support.call(app, "GET", "/login", null, "");
    defer support.free(page);
    try std.testing.expect(std.mem.indexOf(u8, page.body, "Temporary password is <code>test</code>") != null);

    const signed = try support.call(app, "POST", "/login", null, "token=test");
    defer support.free(signed);
    try std.testing.expectEqual(@as(u16, 303), signed.status);
    try std.testing.expectEqualStrings("/dashboard", signed.location.?);
    try std.testing.expect(std.mem.indexOf(u8, signed.set_cookie.?, "depsig_token=test") != null);

    const projects = try support.call(app, "GET", "/v1/projects", "test", "");
    defer support.free(projects);
    try std.testing.expectEqual(@as(u16, 200), projects.status);

    const home = try support.call(app, "GET", "/dashboard", "test", "");
    defer support.free(home);
    try std.testing.expectEqual(@as(u16, 200), home.status);
    try std.testing.expect(std.mem.indexOf(u8, home.body, "Signed in as operator") != null);
}

fn must(app: *@import("depsig").app.App, method: []const u8, path: []const u8, token: []const u8, body: []const u8) !void {
    const res = try support.call(app, method, path, token, body);
    defer support.free(res);
    if (res.status >= 300) return error.RequestFailed;
}
