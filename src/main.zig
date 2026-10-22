const std = @import("std");
const httpz = @import("httpz");
const depsig = @import("depsig");

const Handler = struct {
    app: *depsig.app.App,

    pub fn notFound(self: *Handler, req: *httpz.Request, res: *httpz.Response) !void {
        const header = req.header("authorization");
        const token = if (header) |value| depsig.auth.bearer(value) else if (req.header("cookie")) |value| depsig.auth.cookieToken(value) else null;
        const result = self.app.handle(
            req.arena,
            @tagName(req.method),
            req.url.path,
            token,
            req.body() orelse "",
        ) catch {
            res.status = 500;
            res.content_type = .JSON;
            res.body = "{\"error\":{\"code\":\"internal\",\"message\":\"request failed\"}}";
            return;
        };
        res.status = result.status;
        res.content_type = if (result.html) .HTML else .JSON;
        if (result.location) |location| res.header("Location", location);
        if (result.set_cookie) |cookie| res.header("Set-Cookie", cookie);
        res.body = if (result.body.len == 0) "" else result.body;
    }
};

pub fn main(init: std.process.Init) !void {
    var args = try std.process.Args.Iterator.initAllocator(init.minimal.args, init.gpa);
    defer args.deinit();
    var argv: std.ArrayList([]const u8) = .empty;
    defer argv.deinit(init.gpa);
    while (args.next()) |arg| try argv.append(init.gpa, try init.gpa.dupe(u8, arg));
    defer for (argv.items) |arg| init.gpa.free(arg);
    switch (depsig.cli.action(argv.items)) {
        .serve => return serve(init),
        .usage => {
            try std.Io.File.stdout().writeStreamingAll(init.io, depsig.cli.usage_text);
            return;
        },
        .@"error" => |message| {
            std.Io.File.stderr().writeStreamingAll(init.io, message) catch {};
            std.process.exit(1);
        },
        .import => |path| {
            const status = depsig.cli.importFile(init.gpa, init.io, path);
            if (status != 0) std.process.exit(status);
            return;
        },
    }
}

fn serve(init: std.process.Init) !void {
    const allocator = init.gpa;
    const db_path = init.environ_map.get("DEPSIG_DB") orelse "depsig.sqlite";
    const db_z = try allocator.allocSentinel(u8, db_path.len, 0);
    @memcpy(db_z, db_path);
    const listen = init.environ_map.get("DEPSIG_LISTEN") orelse "127.0.0.1:9999";
    const address = parseListen(listen) catch {
        std.log.err("DEPSIG_LISTEN must be an IPv4 address and port, for example 127.0.0.1:9999", .{});
        return error.InvalidListen;
    };
    const bootstrap = init.environ_map.get("DEPSIG_OPERATOR_TOKEN");
    const app = depsig.app.App.open(allocator, init.io, db_z, bootstrap) catch |err| switch (err) {
        error.MissingOperatorToken => {
            std.log.err("set DEPSIG_OPERATOR_TOKEN to bootstrap the first operator credential", .{});
            return err;
        },
        else => return err,
    };

    var handler = Handler{ .app = app };
    var server = try httpz.Server(*Handler).init(init.io, allocator, .{
        .address = address,
        .workers = .{ .count = 1 },
        .request = .{ .max_body_size = 32 * 1024 * 1024 },
    }, &handler);
    defer {
        server.stop();
        server.deinit();
        app.close();
    }
    const router = try server.router(.{});
    _ = router;
    std.log.info("depsig listening on {s}", .{listen});
    try server.listen();
}

fn parseListen(text: []const u8) !httpz.Config.Address {
    const colon = std.mem.lastIndexOfScalar(u8, text, ':') orelse return error.InvalidListen;
    const host = text[0..colon];
    const port = std.fmt.parseInt(u16, text[colon + 1 ..], 10) catch return error.InvalidListen;
    if (std.mem.eql(u8, host, "0.0.0.0")) return .{ .ip = .{ .ip4 = .{ .bytes = .{ 0, 0, 0, 0 }, .port = port } } };
    var parts = std.mem.splitScalar(u8, host, '.');
    var bytes: [4]u8 = undefined;
    for (&bytes) |*byte| {
        const part = parts.next() orelse return error.InvalidListen;
        byte.* = std.fmt.parseInt(u8, part, 10) catch return error.InvalidListen;
    }
    if (parts.next() != null) return error.InvalidListen;
    return .{ .ip = .{ .ip4 = .{ .bytes = bytes, .port = port } } };
}
