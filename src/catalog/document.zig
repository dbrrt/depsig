const std = @import("std");
const Allocator = std.mem.Allocator;
const types = @import("../domain/types.zig");
const model = @import("../domain/model.zig");
const version = @import("../domain/version.zig");
const identity = @import("../domain/identity.zig");

pub const Result = union(enum) {
    ok: []model.RawAdvisory,
    invalid: []const u8,
};

pub fn parse(allocator: Allocator, body: []const u8) Allocator.Error!Result {
    const root_value = std.json.parseFromSliceLeaky(std.json.Value, allocator, body, .{}) catch {
        return .{ .invalid = "document is not JSON" };
    };
    const root = switch (root_value) {
        .object => |obj| obj,
        else => return .{ .invalid = "document is not a JSON object" },
    };
    const list_value = root.get("vulnerabilities") orelse return .{ .invalid = "vulnerabilities must be an array" };
    const list = switch (list_value) {
        .array => |items| items.items,
        else => return .{ .invalid = "vulnerabilities must be an array" },
    };

    var out: std.ArrayList(model.RawAdvisory) = .empty;
    errdefer out.deinit(allocator);
    for (list) |item| {
        const obj = switch (item) {
            .object => |obj| obj,
            else => return .{ .invalid = "each vulnerability must be an object" },
        };
        const id = stringField(obj, "id") orelse return .{ .invalid = "vulnerability id is required" };
        if (id.len == 0) return .{ .invalid = "vulnerability id is required" };
        const aliases = try stringArray(allocator, obj, "aliases") orelse return .{ .invalid = "aliases must be an array of strings" };
        errdefer allocator.free(aliases);
        const label = if (obj.get("severity")) |value| switch (value) {
            .string => |s| types.Severity.parse(s) orelse return .{ .invalid = "severity is not a known band" },
            else => return .{ .invalid = "severity must be a string" },
        } else null;
        const score: ?f64 = if (obj.get("score")) |value| switch (value) {
            .float => |n| n,
            .integer => |n| @floatFromInt(n),
            else => return .{ .invalid = "score must be a number from 0 to 10" },
        } else null;
        if (score) |n| if (n < 0 or n > 10) return .{ .invalid = "score must be a number from 0 to 10" };

        const affected = try parseAffected(allocator, obj) orelse return .{ .invalid = "affected entries are invalid" };
        errdefer allocator.free(affected);
        const cpes = try stringArray(allocator, obj, "cpes") orelse return .{ .invalid = "cpes must be an array of strings" };
        try out.append(allocator, .{
            .id = id,
            .aliases = aliases,
            .label = label,
            .score = score,
            .affected = affected,
            .cpes = cpes,
        });
    }
    return .{ .ok = try out.toOwnedSlice(allocator) };
}

fn parseAffected(allocator: Allocator, obj: std.json.ObjectMap) Allocator.Error!?[]model.Affected {
    const value = obj.get("affected") orelse return try allocator.alloc(model.Affected, 0);
    const items = switch (value) {
        .array => |list| list.items,
        else => return null,
    };
    var out: std.ArrayList(model.Affected) = .empty;
    errdefer out.deinit(allocator);
    for (items) |item| {
        const entry = switch (item) {
            .object => |entry| entry,
            else => return null,
        };
        const purl_raw = stringField(entry, "purl") orelse return null;
        if (std.mem.indexOfScalar(u8, purl_raw, '@') != null) return null;
        const purl = identity.parsePackagePurl(allocator, purl_raw) catch return null;
        errdefer allocator.free(purl);
        const versions = try stringArray(allocator, entry, "versions") orelse return null;
        errdefer allocator.free(versions);
        const ranges = try parseRanges(allocator, entry) orelse return null;
        if (versions.len == 0 and ranges.len == 0) return null;
        try out.append(allocator, .{ .purl = purl, .versions = versions, .ranges = ranges });
    }
    return try out.toOwnedSlice(allocator);
}

fn parseRanges(allocator: Allocator, entry: std.json.ObjectMap) Allocator.Error!?[]model.Range {
    const value = entry.get("ranges") orelse return try allocator.alloc(model.Range, 0);
    const items = switch (value) {
        .array => |list| list.items,
        else => return null,
    };
    var out: std.ArrayList(model.Range) = .empty;
    errdefer out.deinit(allocator);
    for (items) |item| {
        const obj = switch (item) {
            .object => |obj| obj,
            else => return null,
        };
        var it = obj.iterator();
        while (it.next()) |kv| {
            const key = kv.key_ptr.*;
            if (!std.mem.eql(u8, key, "introduced") and !std.mem.eql(u8, key, "fixed")) return null;
        }
        const introduced = switch (optionalBound(obj, "introduced")) {
            .invalid => return null,
            .absent => null,
            .value => |s| s,
        };
        const fixed = switch (optionalBound(obj, "fixed")) {
            .invalid => return null,
            .absent => null,
            .value => |s| s,
        };
        if (introduced == null and fixed == null) return null;
        if (introduced) |bound| if (version.parse(bound) == null) return null;
        if (fixed) |bound| if (version.parse(bound) == null) return null;
        try out.append(allocator, .{ .introduced = introduced, .fixed = fixed });
    }
    return try out.toOwnedSlice(allocator);
}

const Bound = union(enum) { absent, invalid, value: []const u8 };

fn optionalBound(obj: std.json.ObjectMap, key: []const u8) Bound {
    const value = obj.get(key) orelse return .absent;
    return switch (value) {
        .string => |s| if (s.len == 0) .invalid else .{ .value = s },
        else => .invalid,
    };
}

fn stringField(obj: std.json.ObjectMap, key: []const u8) ?[]const u8 {
    const value = obj.get(key) orelse return null;
    return switch (value) {
        .string => |s| s,
        else => null,
    };
}

fn stringArray(allocator: Allocator, obj: std.json.ObjectMap, key: []const u8) Allocator.Error!?[][]const u8 {
    const value = obj.get(key) orelse return try allocator.alloc([]const u8, 0);
    const items = switch (value) {
        .array => |list| list.items,
        else => return null,
    };
    var out: std.ArrayList([]const u8) = .empty;
    errdefer out.deinit(allocator);
    for (items) |item| {
        const text = switch (item) {
            .string => |s| s,
            else => return null,
        };
        if (text.len == 0) return null;
        try out.append(allocator, text);
    }
    return try out.toOwnedSlice(allocator);
}

pub fn encodeAffected(allocator: Allocator, items: []const model.Affected) Allocator.Error![]u8 {
    const jsonx = @import("../jsonx.zig");
    var buf = jsonx.Buf.init(allocator);
    errdefer buf.deinit();
    try buf.writeByte('[');
    for (items, 0..) |item, i| {
        if (i != 0) try buf.writeByte(',');
        try buf.write("{\"purl\":");
        try buf.string(item.purl);
        try buf.write(",\"versions\":");
        try writeStrings(&buf, item.versions);
        try buf.write(",\"ranges\":[");
        for (item.ranges, 0..) |range, ri| {
            if (ri != 0) try buf.writeByte(',');
            try buf.writeByte('{');
            var wrote = false;
            if (range.introduced) |bound| {
                try buf.write("\"introduced\":");
                try buf.string(bound);
                wrote = true;
            }
            if (range.fixed) |bound| {
                if (wrote) try buf.writeByte(',');
                try buf.write("\"fixed\":");
                try buf.string(bound);
            }
            try buf.writeByte('}');
        }
        try buf.write("]}");
    }
    try buf.writeByte(']');
    return buf.toOwned();
}

fn writeStrings(buf: *@import("../jsonx.zig").Buf, items: []const []const u8) Allocator.Error!void {
    try buf.writeByte('[');
    for (items, 0..) |item, i| {
        if (i != 0) try buf.writeByte(',');
        try buf.string(item);
    }
    try buf.writeByte(']');
}

pub fn decodeAffected(allocator: Allocator, json: []const u8) ![]model.Affected {
    const wrapped = try std.fmt.allocPrint(allocator, "{{\"affected\":{s}}}", .{json});
    const value = std.json.parseFromSliceLeaky(std.json.Value, allocator, wrapped, .{}) catch return error.Corrupt;
    const obj = switch (value) {
        .object => |obj| obj,
        else => return error.Corrupt,
    };
    return (try parseAffected(allocator, obj)) orelse error.Corrupt;
}

pub fn decodeStringList(allocator: Allocator, json: []const u8) ![][]const u8 {
    const wrapped = try std.fmt.allocPrint(allocator, "{{\"items\":{s}}}", .{json});
    const value = std.json.parseFromSliceLeaky(std.json.Value, allocator, wrapped, .{}) catch return error.Corrupt;
    const obj = switch (value) {
        .object => |obj| obj,
        else => return error.Corrupt,
    };
    return (try stringArray(allocator, obj, "items")) orelse error.Corrupt;
}
