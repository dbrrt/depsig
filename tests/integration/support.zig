const std = @import("std");
const depsig = @import("depsig");

pub const operator = "operator-token";

pub fn boot() !*depsig.app.App {
    return depsig.app.App.open(std.testing.allocator, std.testing.io, null, operator);
}

pub fn call(
    app: *depsig.app.App,
    method: []const u8,
    path: []const u8,
    token: ?[]const u8,
    body: []const u8,
) !depsig.app.Response {
    return app.handle(std.testing.allocator, method, path, token, body);
}

pub fn free(res: depsig.app.Response) void {
    std.testing.allocator.free(res.body);
    if (res.set_cookie) |value| std.testing.allocator.free(value);
    if (res.location) |value| std.testing.allocator.free(value);
}

pub fn json(res: depsig.app.Response) !std.json.Parsed(std.json.Value) {
    return std.json.parseFromSlice(std.json.Value, std.testing.allocator, res.body, .{});
}
