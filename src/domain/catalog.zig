const std = @import("std");
const Allocator = std.mem.Allocator;
const types = @import("types.zig");
const model = @import("model.zig");

pub fn merge(allocator: Allocator, records: []const model.RawAdvisory) Allocator.Error![]model.Vulnerability {
    var nodes: std.ArrayList([]const u8) = .empty;
    defer nodes.deinit(allocator);
    var index = std.StringHashMap(usize).init(allocator);
    defer index.deinit();
    var parent: std.ArrayList(usize) = .empty;
    defer parent.deinit(allocator);

    const intern = struct {
        fn find(list: *std.ArrayList(usize), i: usize) usize {
            var cursor = i;
            while (list.items[cursor] != cursor) cursor = list.items[cursor];
            return cursor;
        }
        fn unite(list: *std.ArrayList(usize), a: usize, b: usize) void {
            const ra = find(list, a);
            const rb = find(list, b);
            if (ra != rb) list.items[@max(ra, rb)] = @min(ra, rb);
        }
        fn idOf(
            alloc: Allocator,
            nodes_list: *std.ArrayList([]const u8),
            index_map: *std.StringHashMap(usize),
            parent_list: *std.ArrayList(usize),
            text: []const u8,
        ) Allocator.Error!usize {
            if (index_map.get(text)) |i| return i;
            const i = nodes_list.items.len;
            try nodes_list.append(alloc, text);
            try parent_list.append(alloc, i);
            try index_map.put(text, i);
            return i;
        }
    };

    for (records) |record| {
        const root = try intern.idOf(allocator, &nodes, &index, &parent, record.id);
        for (record.aliases) |alias| {
            const other = try intern.idOf(allocator, &nodes, &index, &parent, alias);
            intern.unite(&parent, root, other);
        }
    }

    var groups: std.ArrayList(std.ArrayList(usize)) = .empty;
    defer {
        for (groups.items) |*g| g.deinit(allocator);
        groups.deinit(allocator);
    }
    var group_at = std.AutoHashMap(usize, usize).init(allocator);
    defer group_at.deinit();

    for (records, 0..) |record, ri| {
        const id_index = index.get(record.id).?;
        const root = intern.find(&parent, id_index);
        if (group_at.get(root)) |gi| {
            try groups.items[gi].append(allocator, ri);
        } else {
            var g: std.ArrayList(usize) = .empty;
            try g.append(allocator, ri);
            try group_at.put(root, groups.items.len);
            try groups.append(allocator, g);
        }
    }

    var out: std.ArrayList(model.Vulnerability) = .empty;
    errdefer out.deinit(allocator);
    for (groups.items) |members| {
        var names: std.ArrayList([]const u8) = .empty;
        defer names.deinit(allocator);
        var seen = std.StringHashMap(void).init(allocator);
        defer seen.deinit();
        for (members.items) |ri| {
            const record = records[ri];
            if (!seen.contains(record.id)) {
                try seen.put(record.id, {});
                try names.append(allocator, record.id);
            }
            for (record.aliases) |alias| if (!seen.contains(alias)) {
                try seen.put(alias, {});
                try names.append(allocator, alias);
            };
        }
        std.mem.sort([]const u8, names.items, {}, less);
        var display: []const u8 = names.items[0];
        for (names.items) |name| if (std.mem.startsWith(u8, name, "CVE-")) {
            display = name;
            break;
        };

        var aliases: std.ArrayList([]const u8) = .empty;
        errdefer aliases.deinit(allocator);
        for (names.items) |name| if (!std.mem.eql(u8, name, display)) try aliases.append(allocator, name);

        var score: ?f64 = null;
        var score_owner: []const u8 = "";
        var label: ?types.Severity = null;
        for (members.items) |ri| {
            const record = records[ri];
            if (record.score) |value| {
                if (score == null or std.mem.order(u8, record.id, score_owner) == .lt) {
                    score = value;
                    score_owner = record.id;
                }
            }
            if (record.label) |value| {
                if (label == null or std.mem.eql(u8, record.id, display)) label = value;
            }
        }
        const severity = if (score) |value| types.Severity.fromScore(value) else (label orelse .unrated);

        var affected: std.ArrayList(model.Affected) = .empty;
        errdefer affected.deinit(allocator);
        var cpes: std.ArrayList([]const u8) = .empty;
        errdefer cpes.deinit(allocator);
        for (members.items) |ri| {
            try affected.appendSlice(allocator, records[ri].affected);
            try cpes.appendSlice(allocator, records[ri].cpes);
        }

        try out.append(allocator, .{
            .id = display,
            .aliases = try aliases.toOwnedSlice(allocator),
            .severity = severity,
            .affected = try affected.toOwnedSlice(allocator),
            .cpes = try cpes.toOwnedSlice(allocator),
        });
    }
    std.mem.sort(model.Vulnerability, out.items, {}, struct {
        fn less(_: void, a: model.Vulnerability, b: model.Vulnerability) bool {
            return std.mem.order(u8, a.id, b.id) == .lt;
        }
    }.less);
    return out.toOwnedSlice(allocator);
}

fn less(_: void, a: []const u8, b: []const u8) bool {
    return std.mem.order(u8, a, b) == .lt;
}
