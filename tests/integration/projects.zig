const std = @import("std");
const support = @import("support.zig");

test "current version follows the newest remaining version after delete" {
    const app = try support.boot();
    defer app.close();

    const first = try support.call(app, "POST", "/v1/projects", support.operator, "{\"name\":\"payments\",\"version\":\"1.0.0\"}");
    defer support.free(first);
    try std.testing.expectEqual(@as(u16, 201), first.status);
    try std.testing.expect(std.mem.indexOf(u8, first.body, "\"is_current\":true") != null);

    const second = try support.call(app, "POST", "/v1/projects", support.operator, "{\"name\":\"payments\",\"version\":\"2.0.0\"}");
    defer support.free(second);
    try std.testing.expectEqual(@as(u16, 201), second.status);
    try std.testing.expect(std.mem.indexOf(u8, second.body, "\"is_current\":false") != null);

    const third = try support.call(app, "POST", "/v1/projects", support.operator, "{\"name\":\"payments\",\"version\":\"0.9.0\"}");
    defer support.free(third);
    try std.testing.expectEqual(@as(u16, 201), third.status);

    const duplicate = try support.call(app, "POST", "/v1/projects", support.operator, "{\"name\":\"payments\",\"version\":\"1.0.0\"}");
    defer support.free(duplicate);
    try std.testing.expectEqual(@as(u16, 409), duplicate.status);

    const empty = try support.call(app, "POST", "/v1/projects", support.operator, "{\"name\":\"\",\"version\":\"1\"}");
    defer support.free(empty);
    try std.testing.expectEqual(@as(u16, 422), empty.status);

    const marked = try support.call(app, "POST", "/v1/projects/payments/versions/2.0.0/current", support.operator, "");
    defer support.free(marked);
    try std.testing.expectEqual(@as(u16, 200), marked.status);
    try std.testing.expect(std.mem.indexOf(u8, marked.body, "\"version\":\"2.0.0\",\"is_current\":true") != null);

    const missing = try support.call(app, "DELETE", "/v1/projects/payments/versions/9.9.9", support.operator, "");
    defer support.free(missing);
    try std.testing.expectEqual(@as(u16, 404), missing.status);

    const dropped_old = try support.call(app, "DELETE", "/v1/projects/payments/versions/1.0.0", support.operator, "");
    defer support.free(dropped_old);
    try std.testing.expectEqual(@as(u16, 200), dropped_old.status);
    const still_current = try support.call(app, "GET", "/v1/projects", support.operator, "");
    defer support.free(still_current);
    try std.testing.expect(std.mem.indexOf(u8, still_current.body, "\"version\":\"2.0.0\",\"is_current\":true") != null);
    try std.testing.expect(std.mem.indexOf(u8, still_current.body, "\"version\":\"1.0.0\"") == null);

    const dropped_current = try support.call(app, "DELETE", "/v1/projects/payments/versions/2.0.0", support.operator, "");
    defer support.free(dropped_current);
    try std.testing.expectEqualStrings("{\"deleted\":true}", dropped_current.body);
    const promoted = try support.call(app, "GET", "/v1/projects", support.operator, "");
    defer support.free(promoted);
    try std.testing.expect(std.mem.indexOf(u8, promoted.body, "\"version\":\"0.9.0\",\"is_current\":true") != null);
    try std.testing.expect(std.mem.indexOf(u8, promoted.body, "2.0.0") == null);

    const pipe = try support.call(app, "POST", "/v1/credentials", support.operator, "{\"role\":\"pipeline\"}");
    defer support.free(pipe);
    const token = try between(pipe.body, "\"token\":\"", "\"");
    const create_refused = try support.call(app, "POST", "/v1/projects", token, "{\"name\":\"other\",\"version\":\"1\"}");
    defer support.free(create_refused);
    try std.testing.expectEqual(@as(u16, 403), create_refused.status);
    const delete_refused = try support.call(app, "DELETE", "/v1/projects/payments/versions/0.9.0", token, "");
    defer support.free(delete_refused);
    try std.testing.expectEqual(@as(u16, 403), delete_refused.status);
    const listed = try support.call(app, "GET", "/v1/projects", support.operator, "");
    defer support.free(listed);
    try std.testing.expect(std.mem.indexOf(u8, listed.body, "\"version\":\"0.9.0\"") != null);
    try std.testing.expect(std.mem.indexOf(u8, listed.body, "\"name\":\"other\"") == null);
}

test "a project is registered without a bill of materials" {
    const app = try support.boot();
    defer app.close();

    const created = try support.call(app, "POST", "/v1/projects", support.operator,
        \\{"name":"checkout","version":"1.0.0","description":"  Payments edge  "}
    );
    defer support.free(created);
    try std.testing.expectEqual(@as(u16, 201), created.status);
    try std.testing.expect(std.mem.indexOf(u8, created.body, "\"description\":\"Payments edge\"") != null);
    try std.testing.expect(std.mem.indexOf(u8, created.body, "\"sbom\":null") != null);

    const blank = try support.call(app, "POST", "/v1/projects", support.operator,
        \\{"name":"checkout","version":"1.1.0","description":"   "}
    );
    defer support.free(blank);
    try std.testing.expectEqual(@as(u16, 201), blank.status);
    try std.testing.expect(std.mem.indexOf(u8, blank.body, "\"description\":null") != null);
    try std.testing.expect(std.mem.indexOf(u8, blank.body, "\"sbom\":null") != null);

    const listed = try support.call(app, "GET", "/v1/projects", support.operator, "");
    defer support.free(listed);
    try std.testing.expect(std.mem.indexOf(u8, listed.body, "\"description\":\"Payments edge\"") != null);
    try std.testing.expectEqual(@as(usize, 2), std.mem.count(u8, listed.body, "\"sbom\":null"));

    const bom = @embedFile("../fixtures/sample-bom.json");
    const published = try support.call(app, "PUT", "/v1/projects/checkout/versions/1.0.0/bom", support.operator, bom);
    defer support.free(published);
    try std.testing.expectEqual(@as(u16, 200), published.status);

    const after = try support.call(app, "GET", "/v1/projects", support.operator, "");
    defer support.free(after);
    try std.testing.expect(std.mem.indexOf(u8, after.body, "\"sbom\":{\"components\":1}") != null);
    try std.testing.expect(std.mem.indexOf(u8, after.body, "\"sbom\":null") != null);

    const edited = try support.call(app, "PATCH", "/v1/projects/checkout/versions/1.0.0", support.operator,
        \\{"description":"Updated edge"}
    );
    defer support.free(edited);
    try std.testing.expectEqual(@as(u16, 200), edited.status);
    try std.testing.expect(std.mem.indexOf(u8, edited.body, "\"description\":\"Updated edge\"") != null);
    try std.testing.expect(std.mem.indexOf(u8, edited.body, "\"sbom\":{\"components\":1}") != null);

    const cleared = try support.call(app, "PATCH", "/v1/projects/checkout/versions/1.0.0", support.operator, "{\"description\":null}");
    defer support.free(cleared);
    try std.testing.expect(std.mem.indexOf(u8, cleared.body, "\"description\":null") != null);

    const missing = try support.call(app, "PATCH", "/v1/projects/checkout/versions/9.9.9", support.operator, "{\"description\":\"x\"}");
    defer support.free(missing);
    try std.testing.expectEqual(@as(u16, 404), missing.status);
}

fn between(body: []const u8, start_mark: []const u8, end_mark: []const u8) ![]const u8 {
    const start = (std.mem.indexOf(u8, body, start_mark) orelse return error.Missing) + start_mark.len;
    const rest = body[start..];
    const end = std.mem.indexOf(u8, rest, end_mark) orelse return error.Missing;
    return rest[0..end];
}
