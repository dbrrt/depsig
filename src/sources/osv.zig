const std = @import("std");
const Allocator = std.mem.Allocator;
const model = @import("../domain/model.zig");
const identity = @import("../domain/identity.zig");
const version = @import("../domain/version.zig");
const jsonx = @import("../jsonx.zig");

const batch_limit = 1000;
const body_limit: usize = 8 * 1024 * 1024;
const osv_root = "https://api.osv.dev";

pub const Pull = union(enum) {
    none,
    catalog: []u8,
    unavailable: []const u8,
};

const Query = struct { purl: []const u8, version: []const u8 };
const Hit = struct { id: []const u8, purl: []const u8, version: []const u8 };

/// Ask OSV which inventoried versions are affected and return a catalog document.
/// `none` means there was no package version to send. The caller leaves the catalog unchanged.
pub fn pull(allocator: Allocator, io: std.Io, components: []const model.Component) !Pull {
    const queries = try collectQueries(allocator, components);
    if (queries.len == 0) return .none;

    var client: std.http.Client = .{ .allocator = allocator, .io = io };
    defer client.deinit();

    var hits: std.ArrayList(Hit) = .empty;
    defer hits.deinit(allocator);
    var ids: std.ArrayList([]const u8) = .empty;
    defer ids.deinit(allocator);
    var seen_ids = std.StringHashMap(void).init(allocator);
    defer seen_ids.deinit();

    var offset: usize = 0;
    while (offset < queries.len) {
        const end = @min(offset + batch_limit, queries.len);
        const payload = try encodeQueries(allocator, queries[offset..end]);
        defer allocator.free(payload);
        const batch = post(&client, allocator, osv_root ++ "/v1/querybatch", payload) catch |err| switch (err) {
            error.OutOfMemory => return error.OutOfMemory,
            else => return .{ .unavailable = "OSV could not be reached" },
        };
        defer allocator.free(batch);
        readBatch(allocator, queries[offset..end], batch, &hits, &ids, &seen_ids) catch |err| switch (err) {
            error.OutOfMemory => return error.OutOfMemory,
            else => return .{ .unavailable = "OSV returned an unexpected document" },
        };
        offset = end;
    }

    var bodies: std.ArrayList([]u8) = .empty;
    defer {
        for (bodies.items) |body| allocator.free(body);
        bodies.deinit(allocator);
    }
    for (ids.items) |id| {
        var url_buf: [256]u8 = undefined;
        const url = std.fmt.bufPrint(&url_buf, osv_root ++ "/v1/vulns/{s}", .{id}) catch return .{ .unavailable = "OSV returned an advisory id that is too long" };
        const body = get(&client, allocator, url) catch |err| switch (err) {
            error.OutOfMemory => return error.OutOfMemory,
            else => return .{ .unavailable = "OSV could not be reached" },
        };
        try bodies.append(allocator, body);
    }

    const catalog = catalogDocument(allocator, hits.items, bodies.items) catch |err| switch (err) {
        error.OutOfMemory => return error.OutOfMemory,
        else => return .{ .unavailable = "OSV returned an advisory that could not be read" },
    };
    return .{ .catalog = catalog };
}

pub fn catalogFromBatch(allocator: Allocator, components: []const model.Component, batch_body: []const u8, vuln_bodies: []const []const u8) ![]u8 {
    const queries = try collectQueries(allocator, components);
    defer allocator.free(queries);
    var hits: std.ArrayList(Hit) = .empty;
    defer hits.deinit(allocator);
    var ids: std.ArrayList([]const u8) = .empty;
    defer ids.deinit(allocator);
    var seen_ids = std.StringHashMap(void).init(allocator);
    defer seen_ids.deinit();
    try readBatch(allocator, queries, batch_body, &hits, &ids, &seen_ids);
    return catalogDocument(allocator, hits.items, vuln_bodies);
}

pub fn queryDocument(allocator: Allocator, components: []const model.Component) ![]u8 {
    const queries = try collectQueries(allocator, components);
    defer allocator.free(queries);
    return encodeQueries(allocator, queries);
}

pub fn catalogDocument(allocator: Allocator, hits: []const Hit, vuln_bodies: []const []const u8) ![]u8 {
    var buf = jsonx.Buf.init(allocator);
    errdefer buf.deinit();
    try buf.write("{\"vulnerabilities\":[");
    var count: usize = 0;
    for (vuln_bodies) |body| {
        const value = std.json.parseFromSliceLeaky(std.json.Value, allocator, body, .{}) catch return error.InvalidOsv;
        const obj = switch (value) {
            .object => |obj| obj,
            else => return error.InvalidOsv,
        };
        if (obj.get("withdrawn") != null) continue;
        const id = stringField(obj, "id") orelse return error.InvalidOsv;
        if (id.len == 0) return error.InvalidOsv;
        if (count != 0) try buf.writeByte(',');
        count += 1;
        try writeAdvisory(&buf, allocator, obj, id, hits);
    }
    try buf.write("]}");
    return buf.toOwned();
}

fn collectQueries(allocator: Allocator, components: []const model.Component) ![]Query {
    var out: std.ArrayList(Query) = .empty;
    errdefer out.deinit(allocator);
    var seen = std.StringHashMap(void).init(allocator);
    defer {
        var it = seen.iterator();
        while (it.next()) |entry| allocator.free(entry.key_ptr.*);
        seen.deinit();
    }
    for (components) |component| {
        if (component.internal) continue;
        const purl = component.package_purl orelse continue;
        if (purl.len == 0 or component.match_version.len == 0) continue;
        const key = try std.fmt.allocPrint(allocator, "{s}\x1f{s}", .{ purl, component.match_version });
        defer allocator.free(key);
        if (seen.contains(key)) continue;
        const owned = try allocator.dupe(u8, key);
        try seen.put(owned, {});
        try out.append(allocator, .{ .purl = purl, .version = component.match_version });
    }
    return out.toOwnedSlice(allocator);
}

fn encodeQueries(allocator: Allocator, queries: []const Query) ![]u8 {
    var buf = jsonx.Buf.init(allocator);
    errdefer buf.deinit();
    try buf.write("{\"queries\":[");
    for (queries, 0..) |query, i| {
        if (i != 0) try buf.writeByte(',');
        try buf.write("{\"version\":");
        try buf.string(query.version);
        try buf.write(",\"package\":{\"purl\":");
        try buf.string(query.purl);
        try buf.write("}}");
    }
    try buf.write("]}");
    return buf.toOwned();
}

fn readBatch(
    allocator: Allocator,
    queries: []const Query,
    body: []const u8,
    hits: *std.ArrayList(Hit),
    ids: *std.ArrayList([]const u8),
    seen_ids: *std.StringHashMap(void),
) !void {
    const value = std.json.parseFromSliceLeaky(std.json.Value, allocator, body, .{}) catch return error.InvalidOsv;
    const obj = switch (value) {
        .object => |obj| obj,
        else => return error.InvalidOsv,
    };
    const results = switch (obj.get("results") orelse return error.InvalidOsv) {
        .array => |items| items.items,
        else => return error.InvalidOsv,
    };
    if (results.len != queries.len) return error.InvalidOsv;
    for (results, queries) |result, query| {
        const row = switch (result) {
            .object => |row| row,
            else => return error.InvalidOsv,
        };
        const vulns = if (row.get("vulns")) |value_vulns| switch (value_vulns) {
            .array => |items| items.items,
            else => return error.InvalidOsv,
        } else continue;
        for (vulns) |vuln| {
            const vuln_obj = switch (vuln) {
                .object => |vuln_obj| vuln_obj,
                else => return error.InvalidOsv,
            };
            const id = stringField(vuln_obj, "id") orelse return error.InvalidOsv;
            const owned = try allocator.dupe(u8, id);
            try hits.append(allocator, .{ .id = owned, .purl = query.purl, .version = query.version });
            if (!seen_ids.contains(owned)) {
                try seen_ids.put(owned, {});
                try ids.append(allocator, owned);
            } else allocator.free(owned);
        }
    }
}

fn writeAdvisory(buf: *jsonx.Buf, allocator: Allocator, obj: std.json.ObjectMap, id: []const u8, hits: []const Hit) !void {
    try buf.write("{\"id\":");
    try buf.string(id);
    try buf.write(",\"aliases\":[");
    if (arrayField(obj, "aliases")) |aliases| {
        var wrote = false;
        for (aliases) |alias| {
            const text = switch (alias) {
                .string => |text| text,
                else => continue,
            };
            if (text.len == 0 or std.mem.eql(u8, text, id)) continue;
            if (wrote) try buf.writeByte(',');
            wrote = true;
            try buf.string(text);
        }
    }
    try buf.writeByte(']');
    if (severityLabel(obj)) |label| {
        try buf.write(",\"severity\":");
        try buf.string(label);
    } else if (severityScore(obj)) |score| {
        var score_buf: [32]u8 = undefined;
        const rendered = std.fmt.bufPrint(&score_buf, "{d}", .{score}) catch "0";
        try buf.write(",\"score\":");
        try buf.write(rendered);
    }
    try buf.write(",\"affected\":[");
    try writeAffected(buf, allocator, obj, id, hits);
    try buf.write("]}");
}

const AffectedAcc = struct {
    versions: std.ArrayList([]const u8) = .empty,
    ranges: std.ArrayList(model.Range) = .empty,
};

fn writeAffected(buf: *jsonx.Buf, allocator: Allocator, obj: std.json.ObjectMap, id: []const u8, hits: []const Hit) !void {
    var groups = std.StringHashMap(AffectedAcc).init(allocator);
    defer {
        var it = groups.iterator();
        while (it.next()) |entry| {
            entry.value_ptr.versions.deinit(allocator);
            entry.value_ptr.ranges.deinit(allocator);
        }
        groups.deinit();
    }

    if (arrayField(obj, "affected")) |affected| {
        for (affected) |item| {
            const block = switch (item) {
                .object => |block| block,
                else => continue,
            };
            const purl = affectedPurl(allocator, block) orelse continue;
            const acc = try accFor(&groups, purl);
            try addHitVersions(allocator, acc, id, purl, hits);
            try addRanges(allocator, acc, block);
        }
    }
    for (hits) |hit| {
        if (!std.mem.eql(u8, hit.id, id)) continue;
        const acc = try accFor(&groups, hit.purl);
        try addVersion(allocator, &acc.versions, hit.version);
    }

    var first = true;
    var it = groups.iterator();
    while (it.next()) |entry| {
        const acc = entry.value_ptr;
        if (acc.versions.items.len == 0 and acc.ranges.items.len == 0) continue;
        if (!first) try buf.writeByte(',');
        first = false;
        try buf.write("{\"purl\":");
        try buf.string(entry.key_ptr.*);
        try buf.write(",\"versions\":[");
        for (acc.versions.items, 0..) |item, i| {
            if (i != 0) try buf.writeByte(',');
            try buf.string(item);
        }
        try buf.write("],\"ranges\":[");
        for (acc.ranges.items, 0..) |range, i| {
            if (i != 0) try buf.writeByte(',');
            try buf.writeByte('{');
            var field = false;
            if (range.introduced) |introduced| {
                try buf.write("\"introduced\":");
                try buf.string(introduced);
                field = true;
            }
            if (range.fixed) |fixed| {
                if (field) try buf.writeByte(',');
                try buf.write("\"fixed\":");
                try buf.string(fixed);
            }
            try buf.writeByte('}');
        }
        try buf.write("]}");
    }
}

fn accFor(groups: *std.StringHashMap(AffectedAcc), purl: []const u8) !*AffectedAcc {
    const result = try groups.getOrPut(purl);
    if (!result.found_existing) result.value_ptr.* = .{};
    return result.value_ptr;
}

fn addHitVersions(allocator: Allocator, acc: *AffectedAcc, id: []const u8, purl: []const u8, hits: []const Hit) !void {
    for (hits) |hit| {
        if (!std.mem.eql(u8, hit.id, id) or !std.mem.eql(u8, hit.purl, purl)) continue;
        try addVersion(allocator, &acc.versions, hit.version);
    }
}

fn addVersion(allocator: Allocator, versions: *std.ArrayList([]const u8), version_text: []const u8) !void {
    for (versions.items) |existing| if (std.mem.eql(u8, existing, version_text)) return;
    try versions.append(allocator, version_text);
}

fn addRanges(allocator: Allocator, acc: *AffectedAcc, block: std.json.ObjectMap) !void {
    const ranges = arrayField(block, "ranges") orelse return;
    for (ranges) |item| {
        const range = switch (item) {
            .object => |range| range,
            else => continue,
        };
        const kind = stringField(range, "type") orelse continue;
        if (!std.mem.eql(u8, kind, "SEMVER")) continue;
        const events = arrayField(range, "events") orelse continue;
        var introduced: ?[]const u8 = null;
        for (events) |event| {
            const fields = switch (event) {
                .object => |fields| fields,
                else => continue,
            };
            if (stringField(fields, "introduced")) |raw| {
                introduced = normalizeSemver(allocator, raw);
            } else if (stringField(fields, "fixed")) |raw| {
                const fixed = normalizeSemver(allocator, raw);
                if (introduced != null or fixed != null) try acc.ranges.append(allocator, .{ .introduced = introduced, .fixed = fixed });
                introduced = null;
            } else if (stringField(fields, "last_affected")) |raw| {
                if (normalizeSemver(allocator, raw)) |exact| try addVersion(allocator, &acc.versions, exact);
                introduced = null;
            }
        }
        if (introduced) |bound| try acc.ranges.append(allocator, .{ .introduced = bound, .fixed = null });
    }
}

fn affectedPurl(allocator: Allocator, block: std.json.ObjectMap) ?[]const u8 {
    const pkg = switch (block.get("package") orelse return null) {
        .object => |pkg| pkg,
        else => return null,
    };
    if (stringField(pkg, "purl")) |raw| {
        return identity.parsePackagePurl(allocator, raw) catch null;
    }
    const name = stringField(pkg, "name") orelse return null;
    const ecosystem = stringField(pkg, "ecosystem") orelse return null;
    const typ = ecosystemType(ecosystem) orelse return null;
    var raw_buf: [300]u8 = undefined;
    const raw = std.fmt.bufPrint(&raw_buf, "pkg:{s}/{s}", .{ typ, name }) catch return null;
    return identity.parsePackagePurl(allocator, raw) catch null;
}

fn ecosystemType(ecosystem: []const u8) ?[]const u8 {
    if (std.ascii.eqlIgnoreCase(ecosystem, "npm")) return "npm";
    if (std.ascii.eqlIgnoreCase(ecosystem, "pypi")) return "pypi";
    if (std.mem.eql(u8, ecosystem, "Go")) return "golang";
    if (std.mem.eql(u8, ecosystem, "Maven")) return "maven";
    if (std.mem.eql(u8, ecosystem, "crates.io")) return "cargo";
    if (std.mem.eql(u8, ecosystem, "RubyGems")) return "gem";
    if (std.mem.eql(u8, ecosystem, "Packagist")) return "composer";
    if (std.mem.eql(u8, ecosystem, "NuGet")) return "nuget";
    return null;
}

fn severityLabel(obj: std.json.ObjectMap) ?[]const u8 {
    const specific = switch (obj.get("database_specific") orelse return null) {
        .object => |specific| specific,
        else => return null,
    };
    const raw = stringField(specific, "severity") orelse return null;
    if (std.ascii.eqlIgnoreCase(raw, "critical")) return "critical";
    if (std.ascii.eqlIgnoreCase(raw, "high")) return "high";
    if (std.ascii.eqlIgnoreCase(raw, "moderate") or std.ascii.eqlIgnoreCase(raw, "medium")) return "medium";
    if (std.ascii.eqlIgnoreCase(raw, "low")) return "low";
    return null;
}

fn severityScore(obj: std.json.ObjectMap) ?f64 {
    const items = arrayField(obj, "severity") orelse return null;
    for (items) |item| {
        const entry = switch (item) {
            .object => |entry| entry,
            else => continue,
        };
        const score = stringField(entry, "score") orelse continue;
        return std.fmt.parseFloat(f64, score) catch continue;
    }
    return null;
}

fn normalizeSemver(allocator: Allocator, raw: []const u8) ?[]const u8 {
    var s = std.mem.trim(u8, raw, " \t");
    if (s.len >= 2 and s[0] == 'v' and s[1] >= '0' and s[1] <= '9') s = s[1..];
    if (version.parse(s) != null) return s;
    const dots = std.mem.count(u8, s, ".");
    if (dots > 1) return null;
    const padded = if (dots == 0)
        std.fmt.allocPrint(allocator, "{s}.0.0", .{s}) catch return null
    else
        std.fmt.allocPrint(allocator, "{s}.0", .{s}) catch return null;
    if (version.parse(padded) == null) return null;
    return padded;
}

fn post(client: *std.http.Client, allocator: Allocator, url: []const u8, payload: []const u8) ![]u8 {
    return exchange(client, allocator, url, payload);
}

fn get(client: *std.http.Client, allocator: Allocator, url: []const u8) ![]u8 {
    return exchange(client, allocator, url, null);
}

fn exchange(client: *std.http.Client, allocator: Allocator, url: []const u8, payload: ?[]const u8) ![]u8 {
    var writer: std.Io.Writer.Allocating = .init(allocator);
    defer writer.deinit();
    const result = try client.fetch(.{
        .location = .{ .url = url },
        .method = if (payload != null) .POST else .GET,
        .payload = payload,
        .headers = .{ .content_type = .{ .override = "application/json" }, .user_agent = .{ .override = "depsig" } },
        .response_writer = &writer.writer,
    });
    if (result.status != .ok) return error.OsvStatus;
    const body = try writer.toOwnedSlice();
    if (body.len > body_limit) {
        allocator.free(body);
        return error.OsvStatus;
    }
    return body;
}

fn stringField(obj: std.json.ObjectMap, key: []const u8) ?[]const u8 {
    return switch (obj.get(key) orelse return null) {
        .string => |value| value,
        else => null,
    };
}

fn arrayField(obj: std.json.ObjectMap, key: []const u8) ?[]std.json.Value {
    return switch (obj.get(key) orelse return null) {
        .array => |items| items.items,
        else => null,
    };
}
