const std = @import("std");

pub const SemVer = struct {
    major: u32,
    minor: u32,
    patch: u32,
    pre: []const u8,
};

pub fn parse(raw: []const u8) ?SemVer {
    var body = raw;
    if (std.mem.indexOfScalar(u8, body, '+')) |plus| body = body[0..plus];
    var pre: []const u8 = "";
    if (std.mem.indexOfScalar(u8, body, '-')) |dash| {
        pre = body[dash + 1 ..];
        body = body[0..dash];
        if (pre.len == 0) return null;
        var ids = std.mem.splitScalar(u8, pre, '.');
        while (ids.next()) |id| if (id.len == 0) return null;
    }
    var parts = std.mem.splitScalar(u8, body, '.');
    const major = parts.next() orelse return null;
    const minor = parts.next() orelse return null;
    const patch = parts.next() orelse return null;
    if (parts.next() != null) return null;
    return .{
        .major = parseNum(major) orelse return null,
        .minor = parseNum(minor) orelse return null,
        .patch = parseNum(patch) orelse return null,
        .pre = pre,
    };
}

pub fn order(a: SemVer, b: SemVer) std.math.Order {
    if (a.major != b.major) return std.math.order(a.major, b.major);
    if (a.minor != b.minor) return std.math.order(a.minor, b.minor);
    if (a.patch != b.patch) return std.math.order(a.patch, b.patch);
    if (a.pre.len == 0 and b.pre.len == 0) return .eq;
    if (a.pre.len == 0) return .gt;
    if (b.pre.len == 0) return .lt;
    return orderPre(a.pre, b.pre);
}

pub fn inRange(version: []const u8, introduced: ?[]const u8, fixed: ?[]const u8) bool {
    const parsed = parse(version) orelse return false;
    if (introduced) |bound| {
        const intro = parse(bound) orelse return false;
        if (order(parsed, intro) == .lt) return false;
    }
    if (fixed) |bound| {
        const fix = parse(bound) orelse return false;
        if (order(parsed, fix) != .lt) return false;
    }
    return true;
}

fn parseNum(s: []const u8) ?u32 {
    if (s.len == 0) return null;
    for (s) |c| if (c < '0' or c > '9') return null;
    return std.fmt.parseInt(u32, s, 10) catch null;
}

fn orderPre(a: []const u8, b: []const u8) std.math.Order {
    var as = std.mem.splitScalar(u8, a, '.');
    var bs = std.mem.splitScalar(u8, b, '.');
    while (true) {
        const ai = as.next();
        const bi = bs.next();
        if (ai == null and bi == null) return .eq;
        if (ai == null) return .lt;
        if (bi == null) return .gt;
        const cmp = orderId(ai.?, bi.?);
        if (cmp != .eq) return cmp;
    }
}

fn orderId(a: []const u8, b: []const u8) std.math.Order {
    const a_num = parseNum(a);
    const b_num = parseNum(b);
    if (a_num != null and b_num != null) return std.math.order(a_num.?, b_num.?);
    if (a_num != null) return .lt;
    if (b_num != null) return .gt;
    return std.mem.order(u8, a, b);
}
