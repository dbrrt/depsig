const std = @import("std");
const bom = @import("depsig").bom;

fn arena() std.heap.ArenaAllocator {
    return .init(std.testing.allocator);
}

test "rejects a document that is not CycloneDX json 1.5 or 1.6" {
    var a = arena();
    defer a.deinit();
    const parsed = try bom.parse(a.allocator(), "{ \"hello\": \"world\" }");
    switch (parsed) {
        .ok => return error.UnexpectedOk,
        .invalid => {},
    }
}

test "empty component list is accepted" {
    var a = arena();
    defer a.deinit();
    const parsed = try bom.parse(a.allocator(),
        \\{"bomFormat":"CycloneDX","specVersion":"1.5","components":[]}
    );
    switch (parsed) {
        .ok => |components| try std.testing.expectEqual(@as(usize, 0), components.len),
        .invalid => |message| std.debug.print("{s}\n", .{message}),
    }
    try std.testing.expect(parsed == .ok);
}

test "missing name or version is rejected" {
    var a = arena();
    defer a.deinit();
    const parsed = try bom.parse(a.allocator(),
        \\{"bomFormat":"CycloneDX","specVersion":"1.6","components":[{"name":"lib"}]}
    );
    try std.testing.expect(parsed == .invalid);
}

test "duplicate identities collapse and the internal mark is presence-only" {
    var a = arena();
    defer a.deinit();
    const parsed = try bom.parse(a.allocator(),
        \\{"bomFormat":"CycloneDX","specVersion":"1.6","components":[
        \\  {"name":"left-pad","version":"1.0.0","purl":"pkg:npm/left-pad@1.0.0","properties":[{"name":"dependencytrack:internal:is-internal-component","value":"no"}]},
        \\  {"name":"left-pad","version":"9.9.9","purl":"pkg:npm/left-pad@1.0.0"}
        \\]}
    );
    const components = switch (parsed) {
        .ok => |components| components,
        .invalid => |message| {
            std.debug.print("{s}\n", .{message});
            return error.UnexpectedInvalid;
        },
    };
    try std.testing.expectEqual(@as(usize, 1), components.len);
    try std.testing.expect(components[0].internal);
    try std.testing.expectEqualStrings("left-pad", components[0].name);
}

test "more than 20000 components is rejected" {
    var a = arena();
    defer a.deinit();
    var body: std.ArrayList(u8) = .empty;
    defer body.deinit(a.allocator());
    try body.appendSlice(a.allocator(), "{\"bomFormat\":\"CycloneDX\",\"specVersion\":\"1.6\",\"components\":[");
    var i: usize = 0;
    while (i < 20_001) : (i += 1) {
        if (i != 0) try body.append(a.allocator(), ',');
        try body.appendSlice(a.allocator(), "{\"name\":\"n\",\"version\":\"1\"}");
    }
    try body.appendSlice(a.allocator(), "]}");
    const parsed = try bom.parse(a.allocator(), body.items);
    try std.testing.expect(parsed == .invalid);
}
