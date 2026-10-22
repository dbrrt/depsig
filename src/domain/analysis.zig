const std = @import("std");
const Allocator = std.mem.Allocator;
const model = @import("model.zig");
const version = @import("version.zig");

pub fn match(
    allocator: Allocator,
    components: []const model.Component,
    vulns: []const model.Vulnerability,
) Allocator.Error![]model.DesiredFinding {
    var out: std.ArrayList(model.DesiredFinding) = .empty;
    errdefer out.deinit(allocator);
    var seen = std.StringHashMap(void).init(allocator);
    defer seen.deinit();
    var keys: std.ArrayList([]u8) = .empty;
    defer {
        for (keys.items) |key| allocator.free(key);
        keys.deinit(allocator);
    }

    for (components) |component| {
        for (vulns) |vuln| {
            if (!affects(component, vuln)) continue;
            const key = try std.fmt.allocPrint(allocator, "{s}\x1f{s}", .{ component.identity, vuln.id });
            defer allocator.free(key);
            if (seen.contains(key)) continue;
            const owned = try allocator.dupe(u8, key);
            try keys.append(allocator, owned);
            try seen.put(owned, {});
            try out.append(allocator, .{
                .component_identity = component.identity,
                .vulnerability_id = vuln.id,
                .severity = vuln.severity,
                .aliases = vuln.aliases,
            });
        }
    }
    return out.toOwnedSlice(allocator);
}

fn affects(component: model.Component, vuln: model.Vulnerability) bool {
    if (component.cpe) |cpe| {
        for (vuln.cpes) |listed| if (std.mem.eql(u8, cpe, listed)) return true;
    }
    const package = component.package_purl orelse return false;
    for (vuln.affected) |entry| {
        if (!std.mem.eql(u8, package, entry.purl)) continue;
        for (entry.versions) |exact| if (std.mem.eql(u8, component.match_version, exact)) return true;
        for (entry.ranges) |range| {
            if (version.inRange(component.match_version, range.introduced, range.fixed)) return true;
        }
    }
    return false;
}
