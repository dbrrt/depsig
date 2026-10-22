const std = @import("std");
const Allocator = std.mem.Allocator;
const store_mod = @import("../store/sqlite.zig");
const types = @import("../domain/types.zig");
const bom = @import("../bom/cyclonedx.zig");
const bom_import = @import("../bom/import.zig");
const document = @import("../catalog/document.zig");
const catalog = @import("../domain/catalog.zig");
const jsonx = @import("../jsonx.zig");
const osv = @import("../sources/osv.zig");
const auth = @import("auth.zig");
const pages = @import("pages.zig");

const Store = store_mod.Store;

pub const Response = struct {
    status: u16,
    body: []u8,
    html: bool = false,
    set_cookie: ?[]u8 = null,
    location: ?[]u8 = null,
};

pub fn dispatch(
    store: *Store,
    io: std.Io,
    arena: Allocator,
    method: []const u8,
    path: []const u8,
    token: ?[]const u8,
    body: []const u8,
) !Response {
    if (matchPage(method, path)) |page| return handlePage(store, arena, page, method, token, body);
    const cred = if (token) |value| try store.authenticate(arena, value) else null;
    if (cred == null or cred.?.revoked) return err(arena, 401, "unauthorized", "credential required");
    const actor = cred.?;
    const parts = try splitPath(arena, path) orelse return err(arena, 404, "not_found", "unknown route");
    const now = unixSeconds(io);

    if (parts.len == 2 and eql(parts[0], "v1") and eql(parts[1], "projects")) {
        if (eql(method, "GET")) return listProjects(store, arena);
        if (eql(method, "POST")) {
            if (actor.role != .operator) return forbidden(arena);
            return createProject(store, arena, body, now);
        }
    }
    if (parts.len == 2 and eql(parts[0], "v1") and eql(parts[1], "catalog") and eql(method, "PUT")) {
        if (actor.role != .operator) return forbidden(arena);
        return putCatalog(store, arena, body);
    }
    if (parts.len == 2 and eql(parts[0], "v1") and eql(parts[1], "analysis") and eql(method, "POST")) {
        return postAnalysis(store, arena);
    }
    if (parts.len == 3 and eql(parts[0], "v1") and eql(parts[1], "sources") and eql(parts[2], "osv") and eql(method, "POST")) {
        if (actor.role != .operator) return forbidden(arena);
        return postOsv(store, io, arena);
    }
    if (parts.len == 2 and eql(parts[0], "v1") and eql(parts[1], "credentials") and eql(method, "POST")) {
        if (actor.role != .operator) return forbidden(arena);
        return createCredential(store, io, arena, body);
    }
    if (parts.len == 3 and eql(parts[0], "v1") and eql(parts[1], "credentials") and eql(method, "DELETE")) {
        if (actor.role != .operator) return forbidden(arena);
        return revokeCredential(store, arena, parts[2]);
    }
    if (parts.len == 4 and eql(parts[0], "v1") and eql(parts[1], "findings") and eql(parts[3], "triage") and eql(method, "POST")) {
        if (actor.role != .operator) return forbidden(arena);
        return postTriage(store, arena, parts[2], actor.id, now, body);
    }
    if (parts.len == 4 and eql(parts[0], "v1") and eql(parts[1], "findings") and eql(parts[3], "history") and eql(method, "GET")) {
        return getHistory(store, arena, parts[2]);
    }
    if (parts.len >= 5 and eql(parts[0], "v1") and eql(parts[1], "projects") and eql(parts[3], "versions")) {
        const name = parts[2];
        const version = parts[4];
        if (parts.len == 5 and eql(method, "DELETE")) {
            if (actor.role != .operator) return forbidden(arena);
            return deleteProject(store, arena, name, version);
        }
        if (parts.len == 5 and eql(method, "PATCH")) {
            if (actor.role != .operator) return forbidden(arena);
            return updateProject(store, arena, name, version, body);
        }
        if (parts.len == 6 and eql(parts[5], "current") and eql(method, "POST")) {
            if (actor.role != .operator) return forbidden(arena);
            return markCurrent(store, arena, name, version);
        }
        if (parts.len == 6 and eql(parts[5], "bom") and eql(method, "PUT")) {
            return putBom(store, arena, name, version, body);
        }
        if (parts.len == 6 and eql(parts[5], "bom") and eql(method, "GET")) {
            return getBom(store, arena, name, version);
        }
        if (parts.len == 6 and eql(parts[5], "components") and eql(method, "GET")) {
            return getComponents(store, arena, name, version);
        }
        if (parts.len == 6 and eql(parts[5], "findings") and eql(method, "GET")) {
            return getFindings(store, arena, name, version);
        }
    }
    return err(arena, 404, "not_found", "unknown route");
}

fn listProjects(store: *Store, arena: Allocator) !Response {
    const projects = try store.listProjects(arena);
    var buf = jsonx.Buf.init(arena);
    try buf.write("{\"projects\":[");
    for (projects, 0..) |project, i| {
        if (i != 0) try buf.writeByte(',');
        try writeProject(&buf, project);
    }
    try buf.write("]}");
    return ok(arena, 200, buf.slice());
}

fn createProject(store: *Store, arena: Allocator, body: []const u8, now: i64) !Response {
    const parsed = std.json.parseFromSliceLeaky(std.json.Value, arena, body, .{}) catch {
        return err(arena, 422, "invalid_project", "project body is not JSON");
    };
    const obj = switch (parsed) {
        .object => |obj| obj,
        else => return err(arena, 422, "invalid_project", "project body must be an object"),
    };
    const name = switch (obj.get("name") orelse return err(arena, 422, "invalid_project", "name is required")) {
        .string => |s| s,
        else => return err(arena, 422, "invalid_project", "name is required"),
    };
    const version = switch (obj.get("version") orelse return err(arena, 422, "invalid_project", "version is required")) {
        .string => |s| s,
        else => return err(arena, 422, "invalid_project", "version is required"),
    };
    const description = if (obj.get("description")) |value| switch (value) {
        .null => null,
        .string => |s| blk: {
            const trimmed = std.mem.trim(u8, s, " \t\r\n");
            break :blk if (trimmed.len == 0) null else trimmed;
        },
        else => return err(arena, 422, "invalid_project", "description must be a string"),
    } else null;
    return switch (try store.createProject(name, version, description, now)) {
        .invalid => err(arena, 422, "invalid_project", "name and version must be non-empty"),
        .conflict => err(arena, 409, "conflict", "project version already exists"),
        .created => |project| blk: {
            var buf = jsonx.Buf.init(arena);
            try writeProject(&buf, project);
            break :blk ok(arena, 201, buf.slice());
        },
    };
}

fn updateProject(store: *Store, arena: Allocator, name: []const u8, version: []const u8, body: []const u8) !Response {
    const parsed = std.json.parseFromSliceLeaky(std.json.Value, arena, body, .{}) catch {
        return err(arena, 422, "invalid_project", "project body is not JSON");
    };
    const obj = switch (parsed) {
        .object => |obj| obj,
        else => return err(arena, 422, "invalid_project", "project body must be an object"),
    };
    const description = switch (obj.get("description") orelse return err(arena, 422, "invalid_project", "description is required")) {
        .null => null,
        .string => |s| blk: {
            const trimmed = std.mem.trim(u8, s, " \t\r\n");
            break :blk if (trimmed.len == 0) null else trimmed;
        },
        else => return err(arena, 422, "invalid_project", "description must be a string"),
    };
    const project = (try store.updateDescription(arena, name, version, description)) orelse return err(arena, 404, "not_found", "project version not found");
    var buf = jsonx.Buf.init(arena);
    try writeProject(&buf, project);
    return ok(arena, 200, buf.slice());
}

fn markCurrent(store: *Store, arena: Allocator, name: []const u8, version: []const u8) !Response {
    const project = (try store.setCurrent(arena, name, version)) orelse return err(arena, 404, "not_found", "project version not found");
    var buf = jsonx.Buf.init(arena);
    try writeProject(&buf, project);
    return ok(arena, 200, buf.slice());
}

fn deleteProject(store: *Store, arena: Allocator, name: []const u8, version: []const u8) !Response {
    if (!try store.deleteProject(name, version)) return err(arena, 404, "not_found", "project version not found");
    return ok(arena, 200, "{\"deleted\":true}");
}

fn putBom(store: *Store, arena: Allocator, name: []const u8, version: []const u8, body: []const u8) !Response {
    const imported = try bom_import.toCycloneDx(arena, body);
    const cyclonedx = switch (imported) {
        .invalid => |message| return err(arena, 422, "invalid_bom", message),
        .document => |text| text,
    };
    const parsed = try bom.parse(arena, cyclonedx);
    const components = switch (parsed) {
        .invalid => |message| return err(arena, 422, "invalid_bom", message),
        .ok => |components| components,
    };
    const count = (try store.replaceComponents(arena, name, version, components)) orelse return err(arena, 404, "not_found", "project version not found");
    var buf = jsonx.Buf.init(arena);
    try buf.write("{\"components\":");
    try writeInt(&buf, @intCast(count));
    try buf.writeByte('}');
    return ok(arena, 200, buf.slice());
}

fn getBom(store: *Store, arena: Allocator, name: []const u8, version: []const u8) !Response {
    const components = (try store.listComponents(arena, name, version)) orelse return err(arena, 404, "not_found", "project version not found");
    var buf = jsonx.Buf.init(arena);
    try buf.write("{\"bomFormat\":\"CycloneDX\",\"specVersion\":\"1.6\",\"components\":[");
    for (components, 0..) |component, i| {
        if (i != 0) try buf.writeByte(',');
        try buf.write("{\"type\":\"library\",\"name\":");
        try buf.string(component.name);
        try buf.write(",\"version\":");
        try buf.string(component.version);
        if (component.group) |group| {
            try buf.write(",\"group\":");
            try buf.string(group);
        }
        if (component.purl) |purl| {
            try buf.write(",\"purl\":");
            try buf.string(purl);
        }
        if (component.cpe) |cpe| {
            try buf.write(",\"cpe\":");
            try buf.string(cpe);
        }
        try buf.writeByte('}');
    }
    try buf.write("]}");
    return ok(arena, 200, buf.slice());
}

fn getComponents(store: *Store, arena: Allocator, name: []const u8, version: []const u8) !Response {
    const components = (try store.listComponents(arena, name, version)) orelse return err(arena, 404, "not_found", "project version not found");
    var buf = jsonx.Buf.init(arena);
    try buf.write("{\"components\":[");
    for (components, 0..) |component, i| {
        if (i != 0) try buf.writeByte(',');
        try buf.write("{\"identity\":");
        try buf.string(component.identity);
        try buf.write(",\"group\":");
        try buf.nullOrString(component.group);
        try buf.write(",\"name\":");
        try buf.string(component.name);
        try buf.write(",\"version\":");
        try buf.string(component.version);
        try buf.write(",\"purl\":");
        try buf.nullOrString(component.purl);
        try buf.write(",\"cpe\":");
        try buf.nullOrString(component.cpe);
        try buf.write(",\"internal\":");
        try buf.write(if (component.internal) "true" else "false");
        try buf.writeByte('}');
    }
    try buf.write("]}");
    return ok(arena, 200, buf.slice());
}

fn putCatalog(store: *Store, arena: Allocator, body: []const u8) !Response {
    const parsed = try document.parse(arena, body);
    const records = switch (parsed) {
        .invalid => |message| return err(arena, 422, "invalid_catalog", message),
        .ok => |records| records,
    };
    const vulns = try catalog.merge(arena, records);
    try store.replaceCatalog(arena, vulns);
    var buf = jsonx.Buf.init(arena);
    try buf.write("{\"vulnerabilities\":");
    try writeInt(&buf, @intCast(vulns.len));
    try buf.writeByte('}');
    return ok(arena, 200, buf.slice());
}

fn postOsv(store: *Store, io: std.Io, arena: Allocator) !Response {
    const components = try store.inventory(arena);
    const pulled = try osv.pull(arena, io, components);
    switch (pulled) {
        .unavailable => |message| return err(arena, 502, "osv_unavailable", message),
        .none => return ok(arena, 200, try countsBody(arena, 0, try store.vulnerabilityCount(), try store.findingCount())),
        .catalog => |text| {
            const parsed = try document.parse(arena, text);
            const records = switch (parsed) {
                .invalid => |message| return err(arena, 502, "osv_unavailable", message),
                .ok => |records| records,
            };
            const vulns = try catalog.merge(arena, records);
            try store.replaceCatalog(arena, vulns);
            const packages = std.mem.count(u8, try osv.queryDocument(arena, components), "\"purl\":");
            return ok(arena, 200, try countsBody(arena, packages, @intCast(vulns.len), try store.findingCount()));
        },
    }
}

fn countsBody(arena: Allocator, packages: usize, vulnerabilities: i64, findings: i64) ![]u8 {
    var buf = jsonx.Buf.init(arena);
    try buf.write("{\"packages\":");
    try writeInt(&buf, @intCast(packages));
    try buf.write(",\"vulnerabilities\":");
    try writeInt(&buf, vulnerabilities);
    try buf.write(",\"findings\":");
    try writeInt(&buf, findings);
    try buf.writeByte('}');
    return buf.toOwned();
}

fn postAnalysis(store: *Store, arena: Allocator) !Response {
    const counts = try store.analyzeAll(arena);
    var buf = jsonx.Buf.init(arena);
    try buf.write("{\"project_versions\":");
    try writeInt(&buf, counts.project_versions);
    try buf.write(",\"findings\":");
    try writeInt(&buf, counts.findings);
    try buf.writeByte('}');
    return ok(arena, 200, buf.slice());
}

fn getFindings(store: *Store, arena: Allocator, name: []const u8, version: []const u8) !Response {
    const findings = (try store.listFindings(arena, name, version)) orelse return err(arena, 404, "not_found", "project version not found");
    var buf = jsonx.Buf.init(arena);
    try buf.write("{\"findings\":[");
    for (findings, 0..) |finding, i| {
        if (i != 0) try buf.writeByte(',');
        try writeFinding(&buf, finding);
    }
    try buf.write("]}");
    return ok(arena, 200, buf.slice());
}

fn postTriage(store: *Store, arena: Allocator, id_text: []const u8, actor: i64, now: i64, body: []const u8) !Response {
    const id = std.fmt.parseInt(i64, id_text, 10) catch return err(arena, 404, "not_found", "finding not found");
    const parsed = std.json.parseFromSliceLeaky(std.json.Value, arena, body, .{}) catch {
        return err(arena, 422, "invalid_triage", "triage body is not JSON");
    };
    const obj = switch (parsed) {
        .object => |obj| obj,
        else => return err(arena, 422, "invalid_triage", "triage body must be an object"),
    };
    const state_text = switch (obj.get("state") orelse return err(arena, 422, "invalid_triage", "state is required")) {
        .string => |s| s,
        else => return err(arena, 422, "invalid_triage", "state is required"),
    };
    const state = types.State.parse(state_text) orelse return err(arena, 422, "invalid_triage", "state is not recognized");
    const justification = if (obj.get("justification")) |value| switch (value) {
        .string => |s| types.Justification.parse(s) orelse return err(arena, 422, "invalid_triage", "justification is not recognized"),
        .null => null,
        else => return err(arena, 422, "invalid_triage", "justification is not recognized"),
    } else null;
    const note = if (obj.get("note")) |value| switch (value) {
        .string => |s| s,
        .null => null,
        else => return err(arena, 422, "invalid_triage", "note must be a string"),
    } else null;
    return switch (try store.triage(arena, id, actor, now, state, justification, note)) {
        .missing => err(arena, 404, "not_found", "finding not found"),
        .invalid => err(arena, 422, "invalid_triage", "triage change is missing a required justification or note"),
        .updated => |updated| blk: {
            var buf = jsonx.Buf.init(arena);
            try writeFinding(&buf, updated.finding);
            const closer = buf.slice().len - 1;
            buf.list.items = buf.list.items[0..closer];
            try buf.write(",\"history_entries\":");
            try writeInt(&buf, updated.history_entries);
            try buf.writeByte('}');
            break :blk ok(arena, 200, buf.slice());
        },
    };
}

fn getHistory(store: *Store, arena: Allocator, id_text: []const u8) !Response {
    const id = std.fmt.parseInt(i64, id_text, 10) catch return err(arena, 404, "not_found", "finding not found");
    const rows = (try store.history(arena, id)) orelse return err(arena, 404, "not_found", "finding not found");
    var buf = jsonx.Buf.init(arena);
    try buf.write("{\"history\":[");
    for (rows, 0..) |row, i| {
        if (i != 0) try buf.writeByte(',');
        try buf.write("{\"at\":");
        try writeInt(&buf, row.at);
        try buf.write(",\"actor_credential_id\":");
        try writeInt(&buf, row.actor_credential_id);
        try buf.write(",\"from_state\":");
        try buf.string(row.from_state);
        try buf.write(",\"to_state\":");
        try buf.string(row.to_state);
        try buf.write(",\"justification\":");
        try buf.nullOrString(row.justification);
        try buf.write(",\"note\":");
        try buf.nullOrString(row.note);
        try buf.writeByte('}');
    }
    try buf.write("]}");
    return ok(arena, 200, buf.slice());
}

fn createCredential(store: *Store, io: std.Io, arena: Allocator, body: []const u8) !Response {
    const parsed = std.json.parseFromSliceLeaky(std.json.Value, arena, body, .{}) catch {
        return err(arena, 422, "invalid_credential", "credential body is not JSON");
    };
    const obj = switch (parsed) {
        .object => |obj| obj,
        else => return err(arena, 422, "invalid_credential", "credential body must be an object"),
    };
    const role_text = switch (obj.get("role") orelse return err(arena, 422, "invalid_credential", "role is required")) {
        .string => |s| s,
        else => return err(arena, 422, "invalid_credential", "role is required"),
    };
    const role = types.Role.parse(role_text) orelse return err(arena, 422, "invalid_credential", "role must be operator or pipeline");
    var bytes: [24]u8 = undefined;
    io.random(&bytes);
    const hex = "0123456789abcdef";
    var token: [48]u8 = undefined;
    for (bytes, 0..) |byte, i| {
        token[i * 2] = hex[byte >> 4];
        token[i * 2 + 1] = hex[byte & 0x0f];
    }
    const id = try store.insertCredential(role, token[0..]);
    var buf = jsonx.Buf.init(arena);
    try buf.write("{\"id\":");
    try writeInt(&buf, id);
    try buf.write(",\"role\":");
    try buf.string(@tagName(role));
    try buf.write(",\"token\":");
    try buf.string(token[0..]);
    try buf.writeByte('}');
    return ok(arena, 201, buf.slice());
}

fn revokeCredential(store: *Store, arena: Allocator, id_text: []const u8) !Response {
    const id = std.fmt.parseInt(i64, id_text, 10) catch return err(arena, 404, "not_found", "credential not found");
    return switch (try store.revoke(id)) {
        .missing => err(arena, 404, "not_found", "credential not found"),
        .last_operator => err(arena, 409, "conflict", "cannot revoke the last operator credential"),
        .revoked => ok(arena, 200, "{\"revoked\":true}"),
    };
}

fn writeProject(buf: *jsonx.Buf, project: Store.Project) !void {
    try buf.write("{\"id\":");
    try writeInt(buf, project.id);
    try buf.write(",\"name\":");
    try buf.string(project.name);
    try buf.write(",\"version\":");
    try buf.string(project.version);
    try buf.write(",\"is_current\":");
    try buf.write(if (project.is_current) "true" else "false");
    try buf.write(",\"description\":");
    try buf.nullOrString(project.description);
    try buf.write(",\"sbom\":");
    if (!project.has_sbom) {
        try buf.write("null");
    } else {
        try buf.write("{\"components\":");
        try writeInt(buf, project.sbom_components);
        try buf.writeByte('}');
    }
    try buf.write(",\"metrics\":{");
    try buf.write("\"critical\":");
    try writeInt(buf, project.metrics.critical);
    try buf.write(",\"high\":");
    try writeInt(buf, project.metrics.high);
    try buf.write(",\"medium\":");
    try writeInt(buf, project.metrics.medium);
    try buf.write(",\"low\":");
    try writeInt(buf, project.metrics.low);
    try buf.write(",\"unrated\":");
    try writeInt(buf, project.metrics.unrated);
    try buf.write(",\"suppressed\":");
    try writeInt(buf, project.metrics.suppressed);
    try buf.write(",\"open\":");
    try writeInt(buf, project.metrics.open);
    try buf.write(",\"risk\":");
    try writeInt(buf, project.metrics.risk);
    try buf.write("}}");
}

fn writeFinding(buf: *jsonx.Buf, finding: Store.Finding) !void {
    try buf.write("{\"id\":");
    try writeInt(buf, finding.id);
    try buf.write(",\"component_identity\":");
    try buf.string(finding.component_identity);
    try buf.write(",\"vulnerability_id\":");
    try buf.string(finding.vulnerability_id);
    try buf.write(",\"aliases\":");
    try buf.write(finding.aliases_json);
    try buf.write(",\"severity\":");
    try buf.string(finding.severity);
    try buf.write(",\"state\":");
    try buf.string(finding.state);
    try buf.write(",\"justification\":");
    try buf.nullOrString(finding.justification);
    try buf.write(",\"note\":");
    try buf.nullOrString(finding.note);
    try buf.writeByte('}');
}

fn writeInt(buf: *jsonx.Buf, value: i64) !void {
    var tmp: [32]u8 = undefined;
    const printed = std.fmt.bufPrint(&tmp, "{d}", .{value}) catch unreachable;
    try buf.write(printed);
}

const Page = enum { root, login, dashboard, logout };

fn matchPage(method: []const u8, path: []const u8) ?Page {
    const trimmed = if (path.len > 1 and path[path.len - 1] == '/') path[0 .. path.len - 1] else path;
    if (eql(method, "GET") and eql(trimmed, "/")) return .root;
    if (eql(trimmed, "/login") and (eql(method, "GET") or eql(method, "POST"))) return .login;
    if (eql(method, "GET") and eql(trimmed, "/dashboard")) return .dashboard;
    if (eql(method, "GET") and eql(trimmed, "/logout")) return .logout;
    return null;
}

fn handlePage(store: *Store, arena: Allocator, page: Page, method: []const u8, token: ?[]const u8, body: []const u8) !Response {
    return switch (page) {
        .root => redirect(arena, if (try actorRole(store, arena, token) != null) "/dashboard" else "/login", null),
        .logout => redirect(arena, "/login", try clearCookie(arena)),
        .dashboard => dashboard(store, arena, token),
        .login => login(store, arena, method, token, body),
    };
}

fn login(store: *Store, arena: Allocator, method: []const u8, token: ?[]const u8, body: []const u8) !Response {
    if (!eql(method, "POST")) {
        if (try actorRole(store, arena, token) != null) return redirect(arena, "/dashboard", null);
        return html(200, try pages.login(arena, null), null);
    }
    const submitted = (try formToken(arena, body)) orelse {
        return html(200, try pages.login(arena, "token is required"), null);
    };
    if (!cookieSafe(submitted)) {
        return html(200, try pages.login(arena, "token contains a character that cannot be stored in a cookie"), null);
    }
    if (try actorRole(store, arena, submitted) == null) {
        return html(200, try pages.login(arena, "credential required"), null);
    }
    return redirect(arena, "/dashboard", try sessionCookie(arena, submitted));
}

fn dashboard(store: *Store, arena: Allocator, token: ?[]const u8) !Response {
    const role = (try actorRole(store, arena, token)) orelse {
        const clear = if (token != null) try clearCookie(arena) else null;
        return redirect(arena, "/login", clear);
    };
    const projects = try store.listProjects(arena);
    var rows: std.ArrayList(pages.ProjectRow) = .empty;
    for (projects) |project| {
        try rows.append(arena, .{
            .name = project.name,
            .version = project.version,
            .is_current = project.is_current,
        });
    }
    return html(200, try pages.dashboard(arena, role, rows.items), null);
}

fn actorRole(store: *Store, arena: Allocator, token: ?[]const u8) !?[]const u8 {
    const value = token orelse return null;
    const cred = (try store.authenticate(arena, value)) orelse return null;
    if (cred.revoked) return null;
    return @tagName(cred.role);
}

fn html(status: u16, body: []u8, set_cookie: ?[]u8) !Response {
    return .{
        .status = status,
        .body = body,
        .html = true,
        .set_cookie = set_cookie,
    };
}

fn redirect(arena: Allocator, location: []const u8, set_cookie: ?[]u8) !Response {
    return .{
        .status = 303,
        .body = try arena.dupe(u8, "Redirecting.\n"),
        .html = true,
        .set_cookie = set_cookie,
        .location = try arena.dupe(u8, location),
    };
}

fn sessionCookie(arena: Allocator, token: []const u8) ![]u8 {
    return std.fmt.allocPrint(arena, "{s}={s}; Path=/; HttpOnly; SameSite=Lax", .{ auth.cookie_name, token });
}

fn clearCookie(arena: Allocator) ![]u8 {
    return std.fmt.allocPrint(arena, "{s}=; Path=/; HttpOnly; SameSite=Lax; Max-Age=0", .{auth.cookie_name});
}

fn cookieSafe(token: []const u8) bool {
    if (token.len == 0) return false;
    for (token) |c| {
        if (c <= 0x20 or c >= 0x7f) return false;
        if (c == ';' or c == ',' or c == '"' or c == '\\') return false;
    }
    return true;
}

fn formToken(allocator: Allocator, body: []const u8) !?[]u8 {
    var it = std.mem.splitScalar(u8, body, '&');
    while (it.next()) |pair| {
        const prefix = "token=";
        if (!std.mem.startsWith(u8, pair, prefix)) continue;
        const decoded = formDecode(allocator, pair[prefix.len..]) catch |decode_err| switch (decode_err) {
            error.OutOfMemory => return error.OutOfMemory,
            error.InvalidForm => return null,
        };
        if (decoded.len == 0) return null;
        return decoded;
    }
    return null;
}

fn formDecode(allocator: Allocator, raw: []const u8) ![]u8 {
    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(allocator);
    var i: usize = 0;
    while (i < raw.len) : (i += 1) {
        switch (raw[i]) {
            '+' => try out.append(allocator, ' '),
            '%' => {
                if (i + 2 >= raw.len) return error.InvalidForm;
                const byte = std.fmt.parseInt(u8, raw[i + 1 .. i + 3], 16) catch return error.InvalidForm;
                try out.append(allocator, byte);
                i += 2;
            },
            else => try out.append(allocator, raw[i]),
        }
    }
    return out.toOwnedSlice(allocator);
}

fn ok(arena: Allocator, status: u16, body: []const u8) !Response {
    return .{ .status = status, .body = try arena.dupe(u8, body) };
}

fn err(arena: Allocator, status: u16, code: []const u8, message: []const u8) !Response {
    return .{ .status = status, .body = try jsonx.errorBody(arena, code, message) };
}

fn forbidden(arena: Allocator) !Response {
    return err(arena, 403, "forbidden", "credential cannot perform this action");
}

fn eql(a: []const u8, b: []const u8) bool {
    return std.mem.eql(u8, a, b);
}

fn unixSeconds(io: std.Io) i64 {
    const stamp = std.Io.Timestamp.now(io, .real);
    const nanos: i128 = stamp.nanoseconds;
    return @intCast(@divFloor(nanos, std.time.ns_per_s));
}

fn splitPath(allocator: Allocator, path: []const u8) !?[][]const u8 {
    var trimmed = path;
    if (trimmed.len > 1 and trimmed[trimmed.len - 1] == '/') trimmed = trimmed[0 .. trimmed.len - 1];
    if (trimmed.len == 0 or trimmed[0] != '/') return null;
    var parts: std.ArrayList([]const u8) = .empty;
    var it = std.mem.splitScalar(u8, trimmed[1..], '/');
    while (it.next()) |part| {
        if (part.len == 0) return null;
        try parts.append(allocator, try percentDecode(allocator, part) orelse return null);
    }
    return try parts.toOwnedSlice(allocator);
}

fn percentDecode(allocator: Allocator, raw: []const u8) !?[]u8 {
    var out: std.ArrayList(u8) = .empty;
    var i: usize = 0;
    while (i < raw.len) : (i += 1) {
        if (raw[i] == '%') {
            if (i + 2 >= raw.len) return null;
            const byte = std.fmt.parseInt(u8, raw[i + 1 .. i + 3], 16) catch return null;
            try out.append(allocator, byte);
            i += 2;
        } else try out.append(allocator, raw[i]);
    }
    return try out.toOwnedSlice(allocator);
}
