const std = @import("std");
const Allocator = std.mem.Allocator;

pub const Buf = struct {
    list: std.ArrayList(u8) = .empty,
    allocator: Allocator,

    pub fn init(allocator: Allocator) Buf {
        return .{ .allocator = allocator };
    }

    pub fn deinit(self: *Buf) void {
        self.list.deinit(self.allocator);
    }

    pub fn slice(self: *const Buf) []const u8 {
        return self.list.items;
    }

    pub fn toOwned(self: *Buf) Allocator.Error![]u8 {
        return self.list.toOwnedSlice(self.allocator);
    }

    pub fn write(self: *Buf, bytes: []const u8) Allocator.Error!void {
        try self.list.appendSlice(self.allocator, bytes);
    }

    pub fn writeByte(self: *Buf, byte: u8) Allocator.Error!void {
        try self.list.append(self.allocator, byte);
    }

    pub fn string(self: *Buf, value: []const u8) Allocator.Error!void {
        try self.writeByte('"');
        for (value) |c| switch (c) {
            '"' => try self.write("\\\""),
            '\\' => try self.write("\\\\"),
            '\n' => try self.write("\\n"),
            '\r' => try self.write("\\r"),
            '\t' => try self.write("\\t"),
            else => if (c < 0x20) {
                var hex: [6]u8 = undefined;
                const encoded = std.fmt.bufPrint(&hex, "\\u{x:0>4}", .{c}) catch unreachable;
                try self.write(encoded);
            } else {
                try self.writeByte(c);
            },
        };
        try self.writeByte('"');
    }

    pub fn nullOrString(self: *Buf, value: ?[]const u8) Allocator.Error!void {
        if (value) |v| try self.string(v) else try self.write("null");
    }
};

pub fn errorBody(allocator: Allocator, code: []const u8, message: []const u8) Allocator.Error![]u8 {
    var buf = Buf.init(allocator);
    errdefer buf.deinit();
    try buf.write("{\"error\":{\"code\":");
    try buf.string(code);
    try buf.write(",\"message\":");
    try buf.string(message);
    try buf.write("}}");
    return buf.toOwned();
}

pub fn encodeStringList(allocator: Allocator, items: []const []const u8) Allocator.Error![]u8 {
    var buf = Buf.init(allocator);
    errdefer buf.deinit();
    try buf.writeByte('[');
    for (items, 0..) |item, i| {
        if (i != 0) try buf.writeByte(',');
        try buf.string(item);
    }
    try buf.writeByte(']');
    return buf.toOwned();
}
