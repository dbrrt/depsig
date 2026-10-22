const std = @import("std");
const Allocator = std.mem.Allocator;
const Store = @import("store/sqlite.zig").Store;
const routes = @import("http/routes.zig");

pub const Response = routes.Response;

pub const App = struct {
    allocator: Allocator,
    io: std.Io,
    store: Store,
    mutex: std.Io.Mutex = .init,

    pub fn open(allocator: Allocator, io: std.Io, path: ?[*:0]const u8, bootstrap: ?[]const u8) !*App {
        const self = try allocator.create(App);
        errdefer allocator.destroy(self);
        self.* = .{
            .allocator = allocator,
            .io = io,
            .store = try Store.open(path),
        };
        errdefer self.store.close();
        try self.store.migrate();
        if (try self.store.credentialCount() == 0) {
            const token = bootstrap orelse return error.MissingOperatorToken;
            _ = try self.store.insertCredential(.operator, token);
        }
        return self;
    }

    pub fn close(self: *App) void {
        self.store.close();
        self.allocator.destroy(self);
    }

    pub fn handle(
        self: *App,
        allocator: Allocator,
        method: []const u8,
        path: []const u8,
        token: ?[]const u8,
        body: []const u8,
    ) !Response {
        try self.mutex.lock(self.io);
        defer self.mutex.unlock(self.io);
        var arena_state = std.heap.ArenaAllocator.init(self.allocator);
        defer arena_state.deinit();
        const built = try routes.dispatch(&self.store, self.io, arena_state.allocator(), method, path, token, body);
        return .{
            .status = built.status,
            .body = try allocator.dupe(u8, built.body),
            .html = built.html,
            .set_cookie = if (built.set_cookie) |value| try allocator.dupe(u8, value) else null,
            .location = if (built.location) |value| try allocator.dupe(u8, value) else null,
        };
    }
};
