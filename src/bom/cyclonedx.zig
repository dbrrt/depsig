const std = @import("std");
const Allocator = std.mem.Allocator;
const types = @import("../domain/types.zig");
const model = @import("../domain/model.zig");
const identity = @import("../domain/identity.zig");

pub const Result = union(enum) {
    ok: []model.Component,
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
    const format = stringField(root, "bomFormat") orelse return .{ .invalid = "bomFormat must be CycloneDX" };
    if (!std.mem.eql(u8, format, "CycloneDX")) return .{ .invalid = "bomFormat must be CycloneDX" };
    const spec = stringField(root, "specVersion") orelse return .{ .invalid = "specVersion must be 1.5 or 1.6" };
    if (!std.mem.eql(u8, spec, "1.5") and !std.mem.eql(u8, spec, "1.6")) {
        return .{ .invalid = "specVersion must be 1.5 or 1.6" };
    }
    const components_value = root.get("components") orelse return .{ .invalid = "components must be an array" };
    const components = switch (components_value) {
        .array => |items| items.items,
        else => return .{ .invalid = "components must be an array" },
    };
    if (components.len > types.max_components) return .{ .invalid = "bill of materials lists more than 20000 components" };

    var out: std.ArrayList(model.Component) = .empty;
    errdefer out.deinit(allocator);
    var seen = std.StringHashMap(void).init(allocator);
    defer seen.deinit();

    for (components) |item| {
        const obj = switch (item) {
            .object => |obj| obj,
            else => return .{ .invalid = "each component must be an object" },
        };
        const name = stringField(obj, "name") orelse return .{ .invalid = "component name is required" };
        const version = stringField(obj, "version") orelse return .{ .invalid = "component version is required" };
        if (name.len == 0 or version.len == 0) return .{ .invalid = "component name and version must be non-empty" };
        const group = emptyAsNull(stringField(obj, "group"));
        const cpe = emptyAsNull(stringField(obj, "cpe"));
        const purl_raw = emptyAsNull(stringField(obj, "purl"));
        const internal = isInternal(obj);

        var component: model.Component = undefined;
        if (purl_raw) |raw| {
            const parsed_purl = identity.parsePurl(allocator, raw, version) catch {
                return .{ .invalid = "component purl is not a package URL with a type and a name" };
            };
            const key = try std.fmt.allocPrint(allocator, "purl:{s}", .{parsed_purl.canonical});
            if (seen.contains(key)) {
                allocator.free(key);
                allocator.free(parsed_purl.canonical);
                allocator.free(parsed_purl.package_purl);
                allocator.free(parsed_purl.version);
                continue;
            }
            try seen.put(key, {});
            component = .{
                .identity = key,
                .group = group,
                .name = name,
                .version = version,
                .purl = raw,
                .package_purl = parsed_purl.package_purl,
                .match_version = parsed_purl.version,
                .cpe = cpe,
                .internal = internal,
            };
            allocator.free(parsed_purl.canonical);
        } else {
            const key = try identity.gnvIdentity(allocator, group orelse "", name, version);
            if (seen.contains(key)) {
                allocator.free(key);
                continue;
            }
            try seen.put(key, {});
            component = .{
                .identity = key,
                .group = group,
                .name = name,
                .version = version,
                .purl = null,
                .package_purl = null,
                .match_version = version,
                .cpe = cpe,
                .internal = internal,
            };
        }
        try out.append(allocator, component);
    }
    return .{ .ok = try out.toOwnedSlice(allocator) };
}

fn stringField(obj: std.json.ObjectMap, key: []const u8) ?[]const u8 {
    const value = obj.get(key) orelse return null;
    return switch (value) {
        .string => |s| s,
        else => null,
    };
}

fn emptyAsNull(value: ?[]const u8) ?[]const u8 {
    const text = value orelse return null;
    if (text.len == 0) return null;
    return text;
}

fn isInternal(obj: std.json.ObjectMap) bool {
    const value = obj.get("properties") orelse return false;
    const items = switch (value) {
        .array => |list| list.items,
        else => return false,
    };
    for (items) |item| {
        const prop = switch (item) {
            .object => |prop| prop,
            else => continue,
        };
        const name = stringField(prop, "name") orelse continue;
        if (std.mem.eql(u8, name, "dependencytrack:internal:is-internal-component")) return true;
    }
    return false;
}
