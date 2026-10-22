const std = @import("std");
const Allocator = std.mem.Allocator;

pub const Parsed = struct {
    canonical: []u8,
    package_purl: []u8,
    version: []u8,
};

pub fn gnvIdentity(allocator: Allocator, group: []const u8, name: []const u8, version: []const u8) Allocator.Error![]u8 {
    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(allocator);
    try out.appendSlice(allocator, "gnv:");
    try out.appendSlice(allocator, group);
    try out.append(allocator, 0x1f);
    try out.appendSlice(allocator, name);
    try out.append(allocator, 0x1f);
    try out.appendSlice(allocator, version);
    return out.toOwnedSlice(allocator);
}

/// Package URL with a version. Qualifiers and subpath are dropped. Type is lowercased.
pub fn parsePurl(allocator: Allocator, raw: []const u8, fallback_version: ?[]const u8) error{ InvalidPurl, OutOfMemory }!Parsed {
    var body = stripFragmentAndQuery(raw);
    if (!std.mem.startsWith(u8, body, "pkg:")) return error.InvalidPurl;
    body = body[4..];
    const slash = std.mem.indexOfScalar(u8, body, '/') orelse return error.InvalidPurl;
    if (slash == 0) return error.InvalidPurl;
    const type_raw = body[0..slash];
    var rest = body[slash + 1 ..];
    if (rest.len == 0) return error.InvalidPurl;

    var version_raw: []const u8 = "";
    if (std.mem.lastIndexOfScalar(u8, rest, '@')) |at| {
        version_raw = rest[at + 1 ..];
        rest = rest[0..at];
    }
    const version = if (version_raw.len > 0) version_raw else (fallback_version orelse return error.InvalidPurl);
    if (rest.len == 0) return error.InvalidPurl;

    const typ = try percentDecode(allocator, type_raw);
    defer allocator.free(typ);
    if (typ.len == 0) return error.InvalidPurl;
    for (typ) |c| if (c == '/') return error.InvalidPurl;
    toLower(typ);

    const path = try splitDecoded(allocator, rest);
    defer freeSegments(allocator, path);
    if (path.len == 0) return error.InvalidPurl;
    for (path) |seg| if (seg.len == 0) return error.InvalidPurl;

    const name = path[path.len - 1];
    const namespace = path[0 .. path.len - 1];
    const version_decoded = try percentDecode(allocator, version);
    errdefer allocator.free(version_decoded);
    if (version_decoded.len == 0) return error.InvalidPurl;

    const package_purl = try joinPackage(allocator, typ, namespace, name, null);
    errdefer allocator.free(package_purl);
    const canonical = try joinPackage(allocator, typ, namespace, name, version_decoded);
    return .{
        .canonical = canonical,
        .package_purl = package_purl,
        .version = version_decoded,
    };
}

/// Package URL that must not carry a version. Used by catalog records.
pub fn parsePackagePurl(allocator: Allocator, raw: []const u8) error{ InvalidPurl, OutOfMemory }![]u8 {
    var body = stripFragmentAndQuery(raw);
    if (!std.mem.startsWith(u8, body, "pkg:")) return error.InvalidPurl;
    body = body[4..];
    const slash = std.mem.indexOfScalar(u8, body, '/') orelse return error.InvalidPurl;
    if (versionAt(body[slash + 1 ..]) != null) return error.InvalidPurl;
    if (slash == 0) return error.InvalidPurl;
    const typ = try percentDecode(allocator, body[0..slash]);
    defer allocator.free(typ);
    if (typ.len == 0) return error.InvalidPurl;
    toLower(typ);
    const path = try splitDecoded(allocator, body[slash + 1 ..]);
    defer freeSegments(allocator, path);
    if (path.len == 0) return error.InvalidPurl;
    for (path) |seg| if (seg.len == 0) return error.InvalidPurl;
    return joinPackage(allocator, typ, path[0 .. path.len - 1], path[path.len - 1], null);
}

/// Index of a version separator. A leading `@` on a scoped name is not one.
fn versionAt(rest: []const u8) ?usize {
    var i = rest.len;
    while (i > 0) {
        i -= 1;
        if (rest[i] != '@') continue;
        if (i == 0 or rest[i - 1] == '/') continue;
        return i;
    }
    return null;
}

fn stripFragmentAndQuery(raw: []const u8) []const u8 {
    var body = raw;
    if (std.mem.indexOfScalar(u8, body, '#')) |i| body = body[0..i];
    if (std.mem.indexOfScalar(u8, body, '?')) |i| body = body[0..i];
    return body;
}

fn toLower(bytes: []u8) void {
    for (bytes) |*c| c.* = std.ascii.toLower(c.*);
}

fn splitDecoded(allocator: Allocator, path: []const u8) error{ InvalidPurl, OutOfMemory }![][]u8 {
    var parts: std.ArrayList([]u8) = .empty;
    errdefer {
        for (parts.items) |p| allocator.free(p);
        parts.deinit(allocator);
    }
    var it = std.mem.splitScalar(u8, path, '/');
    while (it.next()) |seg| {
        try parts.append(allocator, try percentDecode(allocator, seg));
    }
    return parts.toOwnedSlice(allocator);
}

fn freeSegments(allocator: Allocator, parts: [][]u8) void {
    for (parts) |p| allocator.free(p);
    allocator.free(parts);
}

fn percentDecode(allocator: Allocator, raw: []const u8) error{ InvalidPurl, OutOfMemory }![]u8 {
    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(allocator);
    var i: usize = 0;
    while (i < raw.len) : (i += 1) {
        if (raw[i] == '%') {
            if (i + 2 >= raw.len) return error.InvalidPurl;
            const byte = std.fmt.parseInt(u8, raw[i + 1 .. i + 3], 16) catch return error.InvalidPurl;
            try out.append(allocator, byte);
            i += 2;
        } else {
            try out.append(allocator, raw[i]);
        }
    }
    return out.toOwnedSlice(allocator);
}

fn joinPackage(
    allocator: Allocator,
    typ: []const u8,
    namespace: []const []const u8,
    name: []const u8,
    version: ?[]const u8,
) Allocator.Error![]u8 {
    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(allocator);
    try out.appendSlice(allocator, "pkg:");
    try out.appendSlice(allocator, typ);
    try out.append(allocator, '/');
    for (namespace) |seg| {
        try out.appendSlice(allocator, seg);
        try out.append(allocator, '/');
    }
    try out.appendSlice(allocator, name);
    if (version) |v| {
        try out.append(allocator, '@');
        try out.appendSlice(allocator, v);
    }
    return out.toOwnedSlice(allocator);
}
