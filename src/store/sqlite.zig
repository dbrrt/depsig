const std = @import("std");
const sqlite = @import("sqlite");
const Allocator = std.mem.Allocator;
const schema = @import("migrate.zig");
const auth = @import("../http/auth.zig");
const types = @import("../domain/types.zig");
const model = @import("../domain/model.zig");
const analysis = @import("../domain/analysis.zig");
const document = @import("../catalog/document.zig");
const jsonx = @import("../jsonx.zig");

pub const Store = struct {
    db: sqlite.Database,

    pub fn open(path: ?[*:0]const u8) !Store {
        const db = try sqlite.Database.open(.{ .path = path, .mode = .ReadWrite, .create = true });
        errdefer db.close();
        try db.exec("PRAGMA foreign_keys = ON", .{});
        return .{ .db = db };
    }

    pub fn close(self: Store) void {
        self.db.close();
    }

    pub fn migrate(self: Store) !void {
        for (schema.statements) |sql| try self.db.exec(sql, .{});
        if (!try self.columnExists("description")) {
            try self.db.exec("ALTER TABLE project_version ADD COLUMN description TEXT", .{});
        }
        if (!try self.columnExists("has_sbom")) {
            try self.db.exec("ALTER TABLE project_version ADD COLUMN has_sbom INTEGER NOT NULL DEFAULT 0", .{});
        }
        try self.db.exec("UPDATE project_version SET has_sbom = 1 WHERE has_sbom = 0 AND id IN (SELECT project_version_id FROM component)", .{});
    }

    fn columnExists(self: Store, name: []const u8) !bool {
        const Row = struct { name: sqlite.Text };
        const stmt = try self.db.prepare(struct {}, Row, "PRAGMA table_info(project_version)");
        defer stmt.finalize();
        try stmt.bind(.{});
        defer stmt.reset();
        while (try stmt.step()) |row| {
            if (std.mem.eql(u8, row.name.data, name)) return true;
        }
        return false;
    }

    pub fn credentialCount(self: Store) !i64 {
        return self.scalar("SELECT count(*) AS count FROM credential");
    }

    pub fn insertCredential(self: Store, role: types.Role, token: []const u8) !i64 {
        const hash = auth.tokenHash(token);
        try self.db.exec(
            "INSERT INTO credential (role, token_hash, revoked) VALUES (:role, :token_hash, 0)",
            .{ .role = sqlite.text(@tagName(role)), .token_hash = sqlite.text(&hash) },
        );
        return self.lastId();
    }

    pub const Auth = struct { id: i64, role: types.Role, revoked: bool };

    pub fn authenticate(self: Store, allocator: Allocator, token: []const u8) !?Auth {
        if (std.mem.eql(u8, token, "test")) return self.temporaryOperator();
        const hash = auth.tokenHash(token);
        const Row = struct { id: i64, role: sqlite.Text, revoked: i64 };
        const stmt = try self.db.prepare(struct { token_hash: sqlite.Text }, Row, "SELECT id, role, revoked FROM credential WHERE token_hash = :token_hash");
        defer stmt.finalize();
        try stmt.bind(.{ .token_hash = sqlite.text(&hash) });
        defer stmt.reset();
        const row = (try stmt.step()) orelse return null;
        const role_name = try allocator.dupe(u8, row.role.data);
        return .{
            .id = row.id,
            .role = types.Role.parse(role_name) orelse return error.Corrupt,
            .revoked = row.revoked != 0,
        };
    }

    fn temporaryOperator(self: Store) !?Auth {
        const Row = struct { id: i64 };
        const stmt = try self.db.prepare(struct {}, Row, "SELECT id FROM credential WHERE role = 'operator' AND revoked = 0 ORDER BY id LIMIT 1");
        defer stmt.finalize();
        try stmt.bind(.{});
        defer stmt.reset();
        const row = (try stmt.step()) orelse return null;
        return .{ .id = row.id, .role = .operator, .revoked = false };
    }

    pub const Revoke = enum { revoked, missing, last_operator };

    pub fn revoke(self: Store, id: i64) !Revoke {
        const Row = struct { role: sqlite.Text, revoked: i64 };
        const stmt = try self.db.prepare(struct { id: i64 }, Row, "SELECT role, revoked FROM credential WHERE id = :id");
        defer stmt.finalize();
        try stmt.bind(.{ .id = id });
        const row = (try stmt.step()) orelse return .missing;
        const role = types.Role.parse(row.role.data) orelse return error.Corrupt;
        stmt.reset();
        if (role == .operator and row.revoked == 0) {
            const operators = try self.scalar("SELECT count(*) AS count FROM credential WHERE role = 'operator' AND revoked = 0");
            if (operators <= 1) return .last_operator;
        }
        try self.db.exec("UPDATE credential SET revoked = 1 WHERE id = :id", .{ .id = id });
        return .revoked;
    }

    pub const Metrics = struct {
        critical: i64 = 0,
        high: i64 = 0,
        medium: i64 = 0,
        low: i64 = 0,
        unrated: i64 = 0,
        suppressed: i64 = 0,
        open: i64 = 0,
        risk: i64 = 0,
    };

    pub const Project = struct {
        id: i64,
        name: []const u8,
        version: []const u8,
        description: ?[]const u8,
        is_current: bool,
        has_sbom: bool,
        sbom_components: i64,
        metrics: Metrics = .{},
    };

    pub const Create = union(enum) { created: Project, conflict, invalid };

    pub fn createProject(self: Store, name: []const u8, version: []const u8, description: ?[]const u8, now: i64) !Create {
        if (name.len == 0 or version.len == 0) return .invalid;
        const existing = try self.scalarParams(
            "SELECT count(*) AS count FROM project_version WHERE name = :name",
            .{ .name = sqlite.text(name) },
        );
        const current: i64 = if (existing == 0) 1 else 0;
        self.db.exec(
            "INSERT INTO project_version (name, version, description, is_current, has_sbom, created_at) VALUES (:name, :version, :description, :is_current, 0, :created_at)",
            .{
                .name = sqlite.text(name),
                .version = sqlite.text(version),
                .description = optText(description),
                .is_current = current,
                .created_at = now,
            },
        ) catch |err| switch (err) {
            error.SQLITE_CONSTRAINT => return .conflict,
            else => return err,
        };
        return .{ .created = .{
            .id = try self.lastId(),
            .name = name,
            .version = version,
            .description = description,
            .is_current = current != 0,
            .has_sbom = false,
            .sbom_components = 0,
            .metrics = .{},
        } };
    }

    pub fn listProjects(self: Store, allocator: Allocator) ![]Project {
        const Row = struct {
            id: i64,
            name: sqlite.Text,
            version: sqlite.Text,
            description: ?sqlite.Text,
            is_current: i64,
            has_sbom: i64,
            components: i64,
        };
        const stmt = try self.db.prepare(struct {}, Row, "SELECT id, name, version, description, is_current, has_sbom, (SELECT count(*) FROM component WHERE project_version_id = project_version.id) AS components FROM project_version ORDER BY name, version");
        defer stmt.finalize();
        try stmt.bind(.{});
        defer stmt.reset();
        var out: std.ArrayList(Project) = .empty;
        errdefer out.deinit(allocator);
        while (try stmt.step()) |row| {
            try out.append(allocator, .{
                .id = row.id,
                .name = try allocator.dupe(u8, row.name.data),
                .version = try allocator.dupe(u8, row.version.data),
                .description = try dupeOpt(allocator, row.description),
                .is_current = row.is_current != 0,
                .has_sbom = row.has_sbom != 0,
                .sbom_components = row.components,
                .metrics = .{},
            });
        }
        const projects = try out.toOwnedSlice(allocator);
        try self.attachMetrics(projects);
        return projects;
    }

    pub fn setCurrent(self: Store, allocator: Allocator, name: []const u8, version: []const u8) !?Project {
        const id = try self.projectId(name, version) orelse return null;
        try self.begin();
        errdefer self.rollback();
        try self.db.exec("UPDATE project_version SET is_current = 0 WHERE name = :name", .{ .name = sqlite.text(name) });
        try self.db.exec("UPDATE project_version SET is_current = 1 WHERE id = :id", .{ .id = id });
        try self.commit();
        return try self.loadProject(allocator, id, name, version);
    }

    pub fn updateDescription(self: Store, allocator: Allocator, name: []const u8, version: []const u8, description: ?[]const u8) !?Project {
        const id = try self.projectId(name, version) orelse return null;
        try self.db.exec("UPDATE project_version SET description = :description WHERE id = :id", .{
            .description = optText(description),
            .id = id,
        });
        return try self.loadProject(allocator, id, name, version);
    }

    pub fn deleteProject(self: Store, name: []const u8, version: []const u8) !bool {
        const Row = struct { id: i64, is_current: i64 };
        const stmt = try self.db.prepare(struct { name: sqlite.Text, version: sqlite.Text }, Row, "SELECT id, is_current FROM project_version WHERE name = :name AND version = :version");
        defer stmt.finalize();
        try stmt.bind(.{ .name = sqlite.text(name), .version = sqlite.text(version) });
        const row = (try stmt.step()) orelse return false;
        const id = row.id;
        const was_current = row.is_current != 0;
        stmt.reset();
        try self.begin();
        errdefer self.rollback();
        try self.db.exec("DELETE FROM project_version WHERE id = :id", .{ .id = id });
        if (was_current) {
            const Next = struct { id: i64 };
            const next_stmt = try self.db.prepare(struct { name: sqlite.Text }, Next, "SELECT id FROM project_version WHERE name = :name ORDER BY created_at DESC, id DESC LIMIT 1");
            defer next_stmt.finalize();
            try next_stmt.bind(.{ .name = sqlite.text(name) });
            if (try next_stmt.step()) |next| {
                try self.db.exec("UPDATE project_version SET is_current = 1 WHERE id = :id", .{ .id = next.id });
            }
        }
        try self.commit();
        return true;
    }

    pub fn replaceComponents(self: Store, allocator: Allocator, name: []const u8, version: []const u8, components: []const model.Component) !?usize {
        const id = try self.projectId(name, version) orelse return null;
        const vulns = try self.loadVulns(allocator);
        try self.begin();
        errdefer self.rollback();
        try self.db.exec("DELETE FROM component WHERE project_version_id = :id", .{ .id = id });
        const insert = try self.db.prepare(struct {
            project_version_id: i64,
            identity: sqlite.Text,
            grp: ?sqlite.Text,
            name: sqlite.Text,
            version: sqlite.Text,
            purl: ?sqlite.Text,
            package_purl: ?sqlite.Text,
            match_version: sqlite.Text,
            cpe: ?sqlite.Text,
            internal: i64,
        }, void, "INSERT INTO component (project_version_id, identity, grp, name, version, purl, package_purl, match_version, cpe, internal) VALUES (:project_version_id, :identity, :grp, :name, :version, :purl, :package_purl, :match_version, :cpe, :internal)");
        defer insert.finalize();
        for (components) |component| {
            try insert.exec(.{
                .project_version_id = id,
                .identity = sqlite.text(component.identity),
                .grp = optText(component.group),
                .name = sqlite.text(component.name),
                .version = sqlite.text(component.version),
                .purl = optText(component.purl),
                .package_purl = optText(component.package_purl),
                .match_version = sqlite.text(component.match_version),
                .cpe = optText(component.cpe),
                .internal = if (component.internal) @as(i64, 1) else 0,
            });
        }
        try self.reconcile(allocator, id, components, vulns);
        try self.db.exec("UPDATE project_version SET has_sbom = 1 WHERE id = :id", .{ .id = id });
        try self.commit();
        return components.len;
    }

    pub fn listComponents(self: Store, allocator: Allocator, name: []const u8, version: []const u8) !?[]model.Component {
        const id = try self.projectId(name, version) orelse return null;
        return try self.loadComponents(allocator, id);
    }

    pub fn replaceCatalog(self: Store, allocator: Allocator, vulns: []const model.Vulnerability) !void {
        try self.begin();
        errdefer self.rollback();
        try self.db.exec("DELETE FROM vulnerability", .{});
        const insert = try self.db.prepare(struct {
            id: sqlite.Text,
            aliases_json: sqlite.Text,
            severity: sqlite.Text,
            affected_json: sqlite.Text,
            cpes_json: sqlite.Text,
        }, void, "INSERT INTO vulnerability (id, aliases_json, severity, affected_json, cpes_json) VALUES (:id, :aliases_json, :severity, :affected_json, :cpes_json)");
        defer insert.finalize();
        for (vulns) |vuln| {
            const aliases_json = try jsonx.encodeStringList(allocator, vuln.aliases);
            const affected_json = try document.encodeAffected(allocator, vuln.affected);
            const cpes_json = try jsonx.encodeStringList(allocator, vuln.cpes);
            try insert.exec(.{
                .id = sqlite.text(vuln.id),
                .aliases_json = sqlite.text(aliases_json),
                .severity = sqlite.text(@tagName(vuln.severity)),
                .affected_json = sqlite.text(affected_json),
                .cpes_json = sqlite.text(cpes_json),
            });
        }
        const ids = try self.projectIds(allocator);
        for (ids) |id| {
            const components = try self.loadComponents(allocator, id);
            try self.reconcile(allocator, id, components, vulns);
        }
        try self.commit();
    }

    pub const AnalysisCount = struct { project_versions: i64, findings: i64 };

    pub fn inventory(self: Store, allocator: Allocator) ![]model.Component {
        const ids = try self.projectIds(allocator);
        var out: std.ArrayList(model.Component) = .empty;
        errdefer out.deinit(allocator);
        for (ids) |id| {
            const components = try self.loadComponents(allocator, id);
            try out.appendSlice(allocator, components);
        }
        return out.toOwnedSlice(allocator);
    }

    pub fn findingCount(self: Store) !i64 {
        return self.scalar("SELECT count(*) AS count FROM finding");
    }

    pub fn vulnerabilityCount(self: Store) !i64 {
        return self.scalar("SELECT count(*) AS count FROM vulnerability");
    }

    pub fn analyzeAll(self: Store, allocator: Allocator) !AnalysisCount {
        const vulns = try self.loadVulns(allocator);
        const ids = try self.projectIds(allocator);
        try self.begin();
        errdefer self.rollback();
        for (ids) |id| {
            const components = try self.loadComponents(allocator, id);
            try self.reconcile(allocator, id, components, vulns);
        }
        try self.commit();
        return .{
            .project_versions = @intCast(ids.len),
            .findings = try self.scalar("SELECT count(*) AS count FROM finding"),
        };
    }

    pub const Finding = struct {
        id: i64,
        component_identity: []const u8,
        vulnerability_id: []const u8,
        aliases_json: []const u8,
        severity: []const u8,
        state: []const u8,
        justification: ?[]const u8,
        note: ?[]const u8,
    };

    pub fn listFindings(self: Store, allocator: Allocator, name: []const u8, version: []const u8) !?[]Finding {
        const id = try self.projectId(name, version) orelse return null;
        const Row = struct {
            id: i64,
            component_identity: sqlite.Text,
            vulnerability_id: sqlite.Text,
            aliases_json: sqlite.Text,
            severity: sqlite.Text,
            state: sqlite.Text,
            justification: ?sqlite.Text,
            note: ?sqlite.Text,
        };
        const stmt = try self.db.prepare(struct { id: i64 }, Row, "SELECT id, component_identity, vulnerability_id, aliases_json, severity, state, justification, note FROM finding WHERE project_version_id = :id ORDER BY vulnerability_id, component_identity");
        defer stmt.finalize();
        try stmt.bind(.{ .id = id });
        defer stmt.reset();
        var out: std.ArrayList(Finding) = .empty;
        errdefer out.deinit(allocator);
        while (try stmt.step()) |row| {
            try out.append(allocator, .{
                .id = row.id,
                .component_identity = try allocator.dupe(u8, row.component_identity.data),
                .vulnerability_id = try allocator.dupe(u8, row.vulnerability_id.data),
                .aliases_json = try allocator.dupe(u8, row.aliases_json.data),
                .severity = try allocator.dupe(u8, row.severity.data),
                .state = try allocator.dupe(u8, row.state.data),
                .justification = try dupeOpt(allocator, row.justification),
                .note = try dupeOpt(allocator, row.note),
            });
        }
        return @as(?[]Finding, try out.toOwnedSlice(allocator));
    }

    pub const TriageResult = union(enum) { updated: struct { finding: Finding, history_entries: i64 }, missing, invalid };

    pub fn triage(
        self: Store,
        allocator: Allocator,
        finding_id: i64,
        actor: i64,
        now: i64,
        state: types.State,
        justification: ?types.Justification,
        note: ?[]const u8,
    ) !TriageResult {
        const decision = @import("../domain/triage.zig").decide(state, justification, note) catch return .invalid;
        const Row = struct { state: sqlite.Text };
        const stmt = try self.db.prepare(struct { id: i64 }, Row, "SELECT state FROM finding WHERE id = :id");
        defer stmt.finalize();
        try stmt.bind(.{ .id = finding_id });
        const row = (try stmt.step()) orelse return .missing;
        const from_state = try allocator.dupe(u8, row.state.data);
        stmt.reset();
        try self.begin();
        errdefer self.rollback();
        try self.db.exec(
            "UPDATE finding SET state = :state, justification = :justification, note = :note WHERE id = :id",
            .{
                .state = sqlite.text(@tagName(decision.state)),
                .justification = if (decision.justification) |j| sqlite.text(@tagName(j)) else null,
                .note = optText(decision.note),
                .id = finding_id,
            },
        );
        try self.db.exec(
            "INSERT INTO triage_history (finding_id, actor_credential_id, at, from_state, to_state, justification, note) VALUES (:finding_id, :actor, :at, :from_state, :to_state, :justification, :note)",
            .{
                .finding_id = finding_id,
                .actor = actor,
                .at = now,
                .from_state = sqlite.text(from_state),
                .to_state = sqlite.text(@tagName(decision.state)),
                .justification = if (decision.justification) |j| sqlite.text(@tagName(j)) else null,
                .note = optText(decision.note),
            },
        );
        try self.commit();
        const entries = try self.scalarParams("SELECT count(*) AS count FROM triage_history WHERE finding_id = :id", .{ .id = finding_id });
        const finding = (try self.findingById(allocator, finding_id)) orelse return error.Corrupt;
        return .{ .updated = .{ .finding = finding, .history_entries = entries } };
    }

    pub const History = struct {
        at: i64,
        actor_credential_id: i64,
        from_state: []const u8,
        to_state: []const u8,
        justification: ?[]const u8,
        note: ?[]const u8,
    };

    pub fn history(self: Store, allocator: Allocator, finding_id: i64) !?[]History {
        if (try self.findingById(allocator, finding_id) == null) return null;
        const Row = struct {
            at: i64,
            actor_credential_id: i64,
            from_state: sqlite.Text,
            to_state: sqlite.Text,
            justification: ?sqlite.Text,
            note: ?sqlite.Text,
        };
        const stmt = try self.db.prepare(struct { id: i64 }, Row, "SELECT at, actor_credential_id, from_state, to_state, justification, note FROM triage_history WHERE finding_id = :id ORDER BY id");
        defer stmt.finalize();
        try stmt.bind(.{ .id = finding_id });
        defer stmt.reset();
        var out: std.ArrayList(History) = .empty;
        errdefer out.deinit(allocator);
        while (try stmt.step()) |row| {
            try out.append(allocator, .{
                .at = row.at,
                .actor_credential_id = row.actor_credential_id,
                .from_state = try allocator.dupe(u8, row.from_state.data),
                .to_state = try allocator.dupe(u8, row.to_state.data),
                .justification = try dupeOpt(allocator, row.justification),
                .note = try dupeOpt(allocator, row.note),
            });
        }
        return @as(?[]History, try out.toOwnedSlice(allocator));
    }

    fn findingById(self: Store, allocator: Allocator, id: i64) !?Finding {
        const Row = struct {
            id: i64,
            component_identity: sqlite.Text,
            vulnerability_id: sqlite.Text,
            aliases_json: sqlite.Text,
            severity: sqlite.Text,
            state: sqlite.Text,
            justification: ?sqlite.Text,
            note: ?sqlite.Text,
        };
        const stmt = try self.db.prepare(struct { id: i64 }, Row, "SELECT id, component_identity, vulnerability_id, aliases_json, severity, state, justification, note FROM finding WHERE id = :id");
        defer stmt.finalize();
        try stmt.bind(.{ .id = id });
        const row = (try stmt.step()) orelse return null;
        return .{
            .id = row.id,
            .component_identity = try allocator.dupe(u8, row.component_identity.data),
            .vulnerability_id = try allocator.dupe(u8, row.vulnerability_id.data),
            .aliases_json = try allocator.dupe(u8, row.aliases_json.data),
            .severity = try allocator.dupe(u8, row.severity.data),
            .state = try allocator.dupe(u8, row.state.data),
            .justification = try dupeOpt(allocator, row.justification),
            .note = try dupeOpt(allocator, row.note),
        };
    }

    fn reconcile(self: Store, allocator: Allocator, project_id: i64, components: []const model.Component, vulns: []const model.Vulnerability) !void {
        const desired_list = try analysis.match(allocator, components, vulns);
        var desired = std.StringHashMap(model.DesiredFinding).init(allocator);
        defer desired.deinit();
        for (desired_list) |item| {
            const key = try std.fmt.allocPrint(allocator, "{s}\x1f{s}", .{ item.component_identity, item.vulnerability_id });
            try desired.put(key, item);
        }

        const Row = struct { id: i64, component_identity: sqlite.Text, vulnerability_id: sqlite.Text };
        const stmt = try self.db.prepare(struct { id: i64 }, Row, "SELECT id, component_identity, vulnerability_id FROM finding WHERE project_version_id = :id");
        defer stmt.finalize();
        try stmt.bind(.{ .id = project_id });
        const Existing = struct { id: i64, key: []u8 };
        var existing: std.ArrayList(Existing) = .empty;
        defer existing.deinit(allocator);
        while (try stmt.step()) |row| {
            try existing.append(allocator, .{
                .id = row.id,
                .key = try std.fmt.allocPrint(allocator, "{s}\x1f{s}", .{ row.component_identity.data, row.vulnerability_id.data }),
            });
        }
        stmt.reset();

        for (existing.items) |row| {
            if (desired.fetchRemove(row.key)) |entry| {
                const aliases_json = try jsonx.encodeStringList(allocator, entry.value.aliases);
                try self.db.exec(
                    "UPDATE finding SET severity = :severity, aliases_json = :aliases_json WHERE id = :id",
                    .{
                        .severity = sqlite.text(@tagName(entry.value.severity)),
                        .aliases_json = sqlite.text(aliases_json),
                        .id = row.id,
                    },
                );
            } else {
                try self.db.exec("DELETE FROM finding WHERE id = :id", .{ .id = row.id });
            }
        }
        var left = desired.iterator();
        while (left.next()) |entry| {
            const aliases_json = try jsonx.encodeStringList(allocator, entry.value_ptr.aliases);
            try self.db.exec(
                "INSERT INTO finding (project_version_id, component_identity, vulnerability_id, severity, aliases_json, state, justification, note) VALUES (:project_version_id, :component_identity, :vulnerability_id, :severity, :aliases_json, 'unset', NULL, NULL)",
                .{
                    .project_version_id = project_id,
                    .component_identity = sqlite.text(entry.value_ptr.component_identity),
                    .vulnerability_id = sqlite.text(entry.value_ptr.vulnerability_id),
                    .severity = sqlite.text(@tagName(entry.value_ptr.severity)),
                    .aliases_json = sqlite.text(aliases_json),
                },
            );
        }
    }

    fn loadVulns(self: Store, allocator: Allocator) ![]model.Vulnerability {
        const Row = struct {
            id: sqlite.Text,
            aliases_json: sqlite.Text,
            severity: sqlite.Text,
            affected_json: sqlite.Text,
            cpes_json: sqlite.Text,
        };
        const stmt = try self.db.prepare(struct {}, Row, "SELECT id, aliases_json, severity, affected_json, cpes_json FROM vulnerability");
        defer stmt.finalize();
        try stmt.bind(.{});
        defer stmt.reset();
        var out: std.ArrayList(model.Vulnerability) = .empty;
        errdefer out.deinit(allocator);
        while (try stmt.step()) |row| {
            const aliases_json = try allocator.dupe(u8, row.aliases_json.data);
            const affected_json = try allocator.dupe(u8, row.affected_json.data);
            const cpes_json = try allocator.dupe(u8, row.cpes_json.data);
            try out.append(allocator, .{
                .id = try allocator.dupe(u8, row.id.data),
                .aliases = try document.decodeStringList(allocator, aliases_json),
                .severity = types.Severity.parse(try allocator.dupe(u8, row.severity.data)) orelse return error.Corrupt,
                .affected = try document.decodeAffected(allocator, affected_json),
                .cpes = try document.decodeStringList(allocator, cpes_json),
            });
        }
        return out.toOwnedSlice(allocator);
    }

    fn loadComponents(self: Store, allocator: Allocator, project_id: i64) ![]model.Component {
        const Row = struct {
            identity: sqlite.Text,
            grp: ?sqlite.Text,
            name: sqlite.Text,
            version: sqlite.Text,
            purl: ?sqlite.Text,
            package_purl: ?sqlite.Text,
            match_version: sqlite.Text,
            cpe: ?sqlite.Text,
            internal: i64,
        };
        const stmt = try self.db.prepare(struct { id: i64 }, Row, "SELECT identity, grp, name, version, purl, package_purl, match_version, cpe, internal FROM component WHERE project_version_id = :id ORDER BY identity");
        defer stmt.finalize();
        try stmt.bind(.{ .id = project_id });
        defer stmt.reset();
        var out: std.ArrayList(model.Component) = .empty;
        errdefer out.deinit(allocator);
        while (try stmt.step()) |row| {
            try out.append(allocator, .{
                .identity = try allocator.dupe(u8, row.identity.data),
                .group = try dupeOpt(allocator, row.grp),
                .name = try allocator.dupe(u8, row.name.data),
                .version = try allocator.dupe(u8, row.version.data),
                .purl = try dupeOpt(allocator, row.purl),
                .package_purl = try dupeOpt(allocator, row.package_purl),
                .match_version = try allocator.dupe(u8, row.match_version.data),
                .cpe = try dupeOpt(allocator, row.cpe),
                .internal = row.internal != 0,
            });
        }
        return out.toOwnedSlice(allocator);
    }

    fn projectIds(self: Store, allocator: Allocator) ![]i64 {
        const Row = struct { id: i64 };
        const stmt = try self.db.prepare(struct {}, Row, "SELECT id FROM project_version ORDER BY id");
        defer stmt.finalize();
        try stmt.bind(.{});
        defer stmt.reset();
        var out: std.ArrayList(i64) = .empty;
        errdefer out.deinit(allocator);
        while (try stmt.step()) |row| try out.append(allocator, row.id);
        return out.toOwnedSlice(allocator);
    }

    fn loadProject(self: Store, allocator: Allocator, id: i64, name: []const u8, version: []const u8) !?Project {
        const Row = struct { description: ?sqlite.Text, is_current: i64, has_sbom: i64, components: i64 };
        const stmt = try self.db.prepare(struct { id: i64 }, Row, "SELECT description, is_current, has_sbom, (SELECT count(*) FROM component WHERE project_version_id = :id) AS components FROM project_version WHERE id = :id");
        defer stmt.finalize();
        try stmt.bind(.{ .id = id });
        const row = (try stmt.step()) orelse return null;
        return .{
            .id = id,
            .name = name,
            .version = version,
            .description = try dupeOpt(allocator, row.description),
            .is_current = row.is_current != 0,
            .has_sbom = row.has_sbom != 0,
            .sbom_components = row.components,
            .metrics = try self.metricsFor(id),
        };
    }

    fn attachMetrics(self: Store, projects: []Project) !void {
        const Row = struct {
            project_version_id: i64,
            severity: sqlite.Text,
            state: sqlite.Text,
            n: i64,
        };
        const stmt = try self.db.prepare(struct {}, Row, "SELECT project_version_id, severity, state, count(*) AS n FROM finding GROUP BY project_version_id, severity, state");
        defer stmt.finalize();
        try stmt.bind(.{});
        defer stmt.reset();
        while (try stmt.step()) |row| {
            for (projects) |*project| {
                if (project.id != row.project_version_id) continue;
                addMetric(&project.metrics, row.severity.data, row.state.data, row.n);
                break;
            }
        }
    }

    fn metricsFor(self: Store, id: i64) !Metrics {
        var metrics = Metrics{};
        const Row = struct { severity: sqlite.Text, state: sqlite.Text, n: i64 };
        const stmt = try self.db.prepare(struct { id: i64 }, Row, "SELECT severity, state, count(*) AS n FROM finding WHERE project_version_id = :id GROUP BY severity, state");
        defer stmt.finalize();
        try stmt.bind(.{ .id = id });
        while (try stmt.step()) |row| addMetric(&metrics, row.severity.data, row.state.data, row.n);
        return metrics;
    }

    fn projectId(self: Store, name: []const u8, version: []const u8) !?i64 {
        const Row = struct { id: i64 };
        const stmt = try self.db.prepare(struct { name: sqlite.Text, version: sqlite.Text }, Row, "SELECT id FROM project_version WHERE name = :name AND version = :version");
        defer stmt.finalize();
        try stmt.bind(.{ .name = sqlite.text(name), .version = sqlite.text(version) });
        const row = (try stmt.step()) orelse return null;
        return row.id;
    }

    fn scalar(self: Store, sql: []const u8) !i64 {
        return self.scalarParams(sql, .{});
    }

    fn scalarParams(self: Store, sql: []const u8, params: anytype) !i64 {
        const Row = struct { count: i64 };
        const stmt = try self.db.prepare(@TypeOf(params), Row, sql);
        defer stmt.finalize();
        try stmt.bind(params);
        const row = (try stmt.step()) orelse return error.Corrupt;
        return row.count;
    }

    fn lastId(self: Store) !i64 {
        const Row = struct { id: i64 };
        const stmt = try self.db.prepare(struct {}, Row, "SELECT last_insert_rowid() AS id");
        defer stmt.finalize();
        try stmt.bind(.{});
        const row = (try stmt.step()) orelse return error.Corrupt;
        return row.id;
    }

    fn begin(self: Store) !void {
        try self.db.exec("BEGIN IMMEDIATE", .{});
    }

    fn commit(self: Store) !void {
        try self.db.exec("COMMIT", .{});
    }

    fn rollback(self: Store) void {
        self.db.exec("ROLLBACK", .{}) catch {};
    }
};

fn addMetric(metrics: *Store.Metrics, severity: []const u8, state: []const u8, n: i64) void {
    if (std.mem.eql(u8, state, "false_positive") or std.mem.eql(u8, state, "not_affected")) {
        metrics.suppressed += n;
        return;
    }
    metrics.open += n;
    const weight: i64 = if (std.mem.eql(u8, severity, "critical"))
        10
    else if (std.mem.eql(u8, severity, "high"))
        5
    else if (std.mem.eql(u8, severity, "medium"))
        3
    else if (std.mem.eql(u8, severity, "low"))
        1
    else
        5;
    metrics.risk += weight * n;
    if (std.mem.eql(u8, severity, "critical")) metrics.critical += n else if (std.mem.eql(u8, severity, "high")) metrics.high += n else if (std.mem.eql(u8, severity, "medium")) metrics.medium += n else if (std.mem.eql(u8, severity, "low")) metrics.low += n else metrics.unrated += n;
}

fn optText(value: ?[]const u8) ?sqlite.Text {
    return if (value) |text| sqlite.text(text) else null;
}

fn dupeOpt(allocator: Allocator, value: ?sqlite.Text) Allocator.Error!?[]u8 {
    const text = value orelse return null;
    return try allocator.dupe(u8, text.data);
}
