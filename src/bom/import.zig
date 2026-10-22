const std = @import("std");
const Allocator = std.mem.Allocator;
const types = @import("../domain/types.zig");
const jsonx = @import("../jsonx.zig");

pub const Result = union(enum) {
    document: []const u8,
    invalid: []const u8,
};

const unrecognized = "unrecognized bill of materials; expected CycloneDX, package.json, package-lock.json, yarn.lock, composer.json, composer.lock, Pipfile.lock, SPDX, go.mod, requirements.txt, Cargo.lock, Gemfile.lock, or pom.xml";
const no_version = "manifest has no dependency with a concrete version";
const too_many = "bill of materials lists more than 20000 components";

const BuildError = Allocator.Error || error{TooMany};

pub fn toCycloneDx(allocator: Allocator, body: []const u8) Allocator.Error!Result {
    const raw = stripBom(std.mem.trim(u8, body, " \t\r\n"));
    if (raw.len == 0) return .{ .invalid = unrecognized };
    if (raw[0] == '[') {
        if (std.json.parseFromSliceLeaky(std.json.Value, allocator, raw, .{})) |_| {
            return .{ .invalid = unrecognized };
        } else |_| {}
    }
    if (raw[0] == '{') {
        const value = std.json.parseFromSliceLeaky(std.json.Value, allocator, raw, .{}) catch {
            return .{ .invalid = "document is not JSON" };
        };
        const obj = switch (value) {
            .object => |obj| obj,
            else => return .{ .invalid = unrecognized },
        };
        if (obj.get("bomFormat") != null) return passthrough(raw, obj);
        if (stringField(obj, "spdxVersion") != null) return complete(try Doc.begin(allocator), importSpdx, obj);
        if (obj.get("lockfileVersion") != null) return complete(try Doc.begin(allocator), importNpmLock, obj);
        if (stringField(obj, "content-hash") != null) return complete(try Doc.begin(allocator), importComposerLock, obj);
        if (objectField(obj, "_meta") != null and (objectField(obj, "default") != null or objectField(obj, "develop") != null)) {
            return complete(try Doc.begin(allocator), importPipfile, obj);
        }
        if (isPackageJson(obj)) return complete(try Doc.begin(allocator), importPackageJson, obj);
        if (objectField(obj, "require") != null or objectField(obj, "require-dev") != null) {
            return complete(try Doc.begin(allocator), importComposerJson, obj);
        }
        if (arrayField(obj, "packages")) |packages| {
            if (packages.len > 0 and packages[0] == .object) {
                const first = packages[0].object;
                if (first.get("versionInfo") != null) return complete(try Doc.begin(allocator), importSpdx, obj);
                if (stringField(first, "name") != null and stringField(first, "version") != null) {
                    return complete(try Doc.begin(allocator), importComposerLock, obj);
                }
            }
        }
        return .{ .invalid = unrecognized };
    }
    return importText(allocator, raw);
}

fn passthrough(raw: []const u8, obj: std.json.ObjectMap) Result {
    const format = stringField(obj, "bomFormat") orelse return .{ .invalid = "bomFormat must be CycloneDX" };
    if (!std.mem.eql(u8, format, "CycloneDX")) return .{ .invalid = "bomFormat must be CycloneDX" };
    return .{ .document = raw };
}

const ImportFn = *const fn (*Doc, std.json.ObjectMap) BuildError!void;

fn complete(doc: Doc, import_fn: ImportFn, obj: std.json.ObjectMap) Allocator.Error!Result {
    var builder = doc;
    import_fn(&builder, obj) catch |err| switch (err) {
        error.TooMany => return .{ .invalid = too_many },
        else => |oom| return oom,
    };
    return builder.finish() catch |err| switch (err) {
        error.TooMany => .{ .invalid = too_many },
        else => |oom| return oom,
    };
}

fn importText(allocator: Allocator, raw: []const u8) Allocator.Error!Result {
    const kind: enum { go, pom, cargo, gem, yarn, requirements, unknown } = if (looksLikeGoMod(raw))
        .go
    else if (std.mem.indexOf(u8, raw, "<dependency>") != null)
        .pom
    else if (std.mem.indexOf(u8, raw, "[[package]]") != null)
        .cargo
    else if (looksLikeGemfile(raw))
        .gem
    else if (looksLikeYarn(raw))
        .yarn
    else if (looksLikeRequirements(raw))
        .requirements
    else
        .unknown;
    if (kind == .unknown) return .{ .invalid = unrecognized };
    var doc = try Doc.begin(allocator);
    const built = switch (kind) {
        .go => doc.importGo(raw),
        .pom => doc.importPom(raw),
        .cargo => doc.importCargo(raw),
        .gem => doc.importGemfile(raw),
        .yarn => doc.importYarn(raw),
        .requirements => doc.importRequirements(raw),
        .unknown => unreachable,
    };
    built catch |err| switch (err) {
        error.TooMany => return .{ .invalid = too_many },
        else => |oom| return oom,
    };
    return doc.finish() catch |err| switch (err) {
        error.TooMany => .{ .invalid = too_many },
        else => |oom| return oom,
    };
}

fn importPackageJson(doc: *Doc, obj: std.json.ObjectMap) BuildError!void {
    const sections = [_][]const u8{ "dependencies", "optionalDependencies", "peerDependencies", "devDependencies" };
    for (sections) |section| {
        if (objectField(obj, section)) |deps| try doc.walkNpmStrings(deps);
    }
}

fn importNpmLock(doc: *Doc, obj: std.json.ObjectMap) BuildError!void {
    if (objectField(obj, "packages")) |packages| {
        var it = packages.iterator();
        while (it.next()) |entry| {
            const key = entry.key_ptr.*;
            if (key.len == 0) continue;
            const pkg = switch (entry.value_ptr.*) {
                .object => |child| child,
                else => continue,
            };
            const version = stringField(pkg, "version") orelse continue;
            const name = npmLockName(key) orelse continue;
            try doc.addNpm(name, version);
        }
        return;
    }
    if (objectField(obj, "dependencies")) |deps| try walkNpmLockV1(doc, deps);
}

fn walkNpmLockV1(doc: *Doc, deps: std.json.ObjectMap) BuildError!void {
    var it = deps.iterator();
    while (it.next()) |entry| {
        const child = switch (entry.value_ptr.*) {
            .object => |child| child,
            else => continue,
        };
        if (stringField(child, "version")) |version| try doc.addNpm(entry.key_ptr.*, version);
        if (objectField(child, "dependencies")) |nested| try walkNpmLockV1(doc, nested);
    }
}

fn importComposerJson(doc: *Doc, obj: std.json.ObjectMap) BuildError!void {
    if (objectField(obj, "require")) |deps| try doc.walkComposer(deps);
    if (objectField(obj, "require-dev")) |deps| try doc.walkComposer(deps);
}

fn importComposerLock(doc: *Doc, obj: std.json.ObjectMap) BuildError!void {
    try doc.walkComposerPackages(arrayField(obj, "packages"));
    try doc.walkComposerPackages(arrayField(obj, "packages-dev"));
}

fn importPipfile(doc: *Doc, obj: std.json.ObjectMap) BuildError!void {
    if (objectField(obj, "default")) |deps| try doc.walkPip(deps);
    if (objectField(obj, "develop")) |deps| try doc.walkPip(deps);
}

fn importSpdx(doc: *Doc, obj: std.json.ObjectMap) BuildError!void {
    const packages = arrayField(obj, "packages") orelse return;
    for (packages) |item| {
        const pkg = switch (item) {
            .object => |pkg| pkg,
            else => continue,
        };
        const name = stringField(pkg, "name") orelse continue;
        if (name.len == 0) continue;
        const purl = spdxPurl(pkg);
        var version_buf: [160]u8 = undefined;
        const version_raw = stringField(pkg, "versionInfo") orelse (if (purl) |value| purlVersion(value) else null) orelse {
            doc.entries += 1;
            continue;
        };
        const version = concreteVersion(version_raw, &version_buf) orelse {
            doc.entries += 1;
            continue;
        };
        try doc.add(name, version, null, purl);
    }
}

const Doc = struct {
    buf: jsonx.Buf,
    count: usize = 0,
    entries: usize = 0,

    fn begin(allocator: Allocator) Allocator.Error!Doc {
        var doc = Doc{ .buf = jsonx.Buf.init(allocator) };
        try doc.buf.write("{\"bomFormat\":\"CycloneDX\",\"specVersion\":\"1.6\",\"components\":[");
        return doc;
    }

    fn finish(self: *Doc) BuildError!Result {
        if (self.entries > 0 and self.count == 0) return .{ .invalid = no_version };
        try self.buf.write("]}");
        return .{ .document = try self.buf.toOwned() };
    }

    fn walkNpmStrings(self: *Doc, deps: std.json.ObjectMap) BuildError!void {
        var it = deps.iterator();
        while (it.next()) |entry| {
            const raw = switch (entry.value_ptr.*) {
                .string => |value| value,
                else => continue,
            };
            try self.addNpm(entry.key_ptr.*, raw);
        }
    }

    fn walkComposer(self: *Doc, deps: std.json.ObjectMap) BuildError!void {
        var it = deps.iterator();
        while (it.next()) |entry| {
            const raw = switch (entry.value_ptr.*) {
                .string => |value| value,
                else => continue,
            };
            try self.addComposer(entry.key_ptr.*, raw);
        }
    }

    fn walkComposerPackages(self: *Doc, packages: ?[]std.json.Value) BuildError!void {
        const items = packages orelse return;
        for (items) |item| {
            const pkg = switch (item) {
                .object => |pkg| pkg,
                else => continue,
            };
            const name = stringField(pkg, "name") orelse continue;
            const version = stringField(pkg, "version") orelse continue;
            try self.addComposer(name, version);
        }
    }

    fn walkPip(self: *Doc, deps: std.json.ObjectMap) BuildError!void {
        var it = deps.iterator();
        while (it.next()) |entry| {
            const pkg = switch (entry.value_ptr.*) {
                .object => |pkg| pkg,
                else => continue,
            };
            const version = stringField(pkg, "version") orelse continue;
            try self.addPypi(entry.key_ptr.*, version);
        }
    }

    fn addNpm(self: *Doc, key: []const u8, raw: []const u8) BuildError!void {
        const spec = splitNpmSpec(key, raw);
        if (spec.name.len == 0) return;
        var version_buf: [160]u8 = undefined;
        const version = concreteVersion(spec.version, &version_buf) orelse {
            self.entries += 1;
            return;
        };
        var namespace: []const u8 = "";
        var bare = spec.name;
        var group: ?[]const u8 = null;
        if (spec.name[0] == '@') {
            const slash = std.mem.indexOfScalar(u8, spec.name, '/') orelse {
                self.entries += 1;
                return;
            };
            if (slash + 1 >= spec.name.len) {
                self.entries += 1;
                return;
            }
            group = spec.name[0..slash];
            namespace = group.?;
            bare = spec.name[slash + 1 ..];
        }
        try self.addCoord("npm", namespace, bare, spec.name, group, version);
    }

    fn addComposer(self: *Doc, full: []const u8, raw: []const u8) BuildError!void {
        if (isComposerPlatform(full)) return;
        if (std.mem.indexOfScalar(u8, full, '/')) |slash| {
            if (slash == 0 or slash + 1 >= full.len) {
                self.entries += 1;
                return;
            }
            try self.addCoord("composer", full[0..slash], full[slash + 1 ..], full, full[0..slash], raw);
        } else {
            try self.addCoord("composer", "", full, full, null, raw);
        }
    }

    fn addPypi(self: *Doc, name_raw: []const u8, raw: []const u8) BuildError!void {
        var name_buf: [200]u8 = undefined;
        const name = normalizePypi(name_raw, &name_buf) orelse {
            self.entries += 1;
            return;
        };
        try self.addCoord("pypi", "", name, name, null, raw);
    }

    fn addGolang(self: *Doc, path: []const u8, raw: []const u8) BuildError!void {
        if (std.mem.lastIndexOfScalar(u8, path, '/')) |slash| {
            if (slash == 0 or slash + 1 >= path.len) {
                self.entries += 1;
                return;
            }
            try self.addCoord("golang", path[0..slash], path[slash + 1 ..], path, null, raw);
        } else {
            try self.addCoord("golang", "", path, path, null, raw);
        }
    }

    fn addMaven(self: *Doc, group: []const u8, artifact: []const u8, raw: []const u8) BuildError!void {
        var display_buf: [300]u8 = undefined;
        const display = std.fmt.bufPrint(&display_buf, "{s}:{s}", .{ group, artifact }) catch {
            self.entries += 1;
            return;
        };
        try self.addCoord("maven", group, artifact, display, group, raw);
    }

    fn addCargo(self: *Doc, name: []const u8, raw: []const u8) BuildError!void {
        try self.addCoord("cargo", "", name, name, null, raw);
    }

    fn addGem(self: *Doc, name: []const u8, raw: []const u8) BuildError!void {
        try self.addCoord("gem", "", name, name, null, raw);
    }

    fn addCoord(self: *Doc, typ: []const u8, namespace: []const u8, bare: []const u8, display: []const u8, group: ?[]const u8, version_raw: []const u8) BuildError!void {
        self.entries += 1;
        var version_buf: [160]u8 = undefined;
        const version = if (looksConcrete(version_raw)) version_raw else (concreteVersion(version_raw, &version_buf) orelse return);
        if (bare.len == 0 or version.len == 0) return;
        const purl = try self.purlOf(typ, namespace, bare, version);
        defer self.buf.allocator.free(purl);
        try self.add(display, version, group, purl);
    }

    fn add(self: *Doc, name: []const u8, version: []const u8, group: ?[]const u8, purl: ?[]const u8) BuildError!void {
        if (self.count >= types.max_components) return error.TooMany;
        if (self.count != 0) try self.buf.writeByte(',');
        self.count += 1;
        try self.buf.write("{\"type\":\"library\",\"name\":");
        try self.buf.string(name);
        try self.buf.write(",\"version\":");
        try self.buf.string(version);
        if (group) |value| {
            try self.buf.write(",\"group\":");
            try self.buf.string(value);
        }
        if (purl) |value| {
            try self.buf.write(",\"purl\":");
            try self.buf.string(value);
        }
        try self.buf.writeByte('}');
    }

    fn purlOf(self: *Doc, typ: []const u8, namespace: []const u8, name: []const u8, version: []const u8) Allocator.Error![]u8 {
        var buf = jsonx.Buf.init(self.buf.allocator);
        errdefer buf.deinit();
        try buf.write("pkg:");
        try appendEncoded(&buf, typ);
        try buf.writeByte('/');
        if (namespace.len > 0) {
            var it = std.mem.splitScalar(u8, namespace, '/');
            var first = true;
            while (it.next()) |seg| {
                if (seg.len == 0) continue;
                if (!first) try buf.writeByte('/');
                first = false;
                try appendEncoded(&buf, seg);
            }
            try buf.writeByte('/');
        }
        try appendEncoded(&buf, name);
        try buf.writeByte('@');
        try appendEncoded(&buf, version);
        return buf.toOwned();
    }

    fn importGo(self: *Doc, body: []const u8) BuildError!void {
        const Mode = enum { top, require, skip };
        var mode = Mode.top;
        var lines = std.mem.splitScalar(u8, body, '\n');
        while (lines.next()) |raw_line| {
            var line = cutComment(raw_line);
            if (line.len == 0) continue;
            if (std.mem.eql(u8, line, "require (")) {
                mode = .require;
                continue;
            }
            if (std.mem.eql(u8, line, "exclude (") or std.mem.eql(u8, line, "retract (") or std.mem.eql(u8, line, "replace (")) {
                mode = .skip;
                continue;
            }
            if (std.mem.eql(u8, line, ")")) {
                mode = .top;
                continue;
            }
            if (mode == .skip) continue;
            if (mode == .top) {
                if (!std.mem.startsWith(u8, line, "require ")) continue;
                line = std.mem.trim(u8, line["require ".len..], " \t");
            }
            var parts = std.mem.tokenizeAny(u8, line, " \t");
            const path = parts.next() orelse continue;
            const version = parts.next() orelse continue;
            try self.addGolang(path, version);
        }
    }

    fn importPom(self: *Doc, body: []const u8) BuildError!void {
        var pos: usize = 0;
        while (std.mem.indexOfPos(u8, body, pos, "<dependency>")) |start| {
            const from = start + "<dependency>".len;
            const end = std.mem.indexOfPos(u8, body, from, "</dependency>") orelse break;
            const block = body[from..end];
            pos = end + "</dependency>".len;
            const group = xmlText(block, "groupId") orelse continue;
            const artifact = xmlText(block, "artifactId") orelse continue;
            const version = xmlText(block, "version") orelse continue;
            if (std.mem.indexOfScalar(u8, version, '$') != null) {
                self.entries += 1;
                continue;
            }
            try self.addMaven(group, artifact, version);
        }
    }

    fn importCargo(self: *Doc, body: []const u8) BuildError!void {
        var name: ?[]const u8 = null;
        var version: ?[]const u8 = null;
        var sourced = false;
        var lines = std.mem.splitScalar(u8, body, '\n');
        while (lines.next()) |raw_line| {
            const line = std.mem.trim(u8, raw_line, " \t\r");
            if (std.mem.eql(u8, line, "[[package]]")) {
                try flushCargo(self, name, version, sourced);
                name = null;
                version = null;
                sourced = false;
                continue;
            }
            if (tomlValue(line, "name")) |value| name = value;
            if (tomlValue(line, "version")) |value| version = value;
            if (tomlValue(line, "source")) |_| sourced = true;
        }
        try flushCargo(self, name, version, sourced);
    }

    fn importGemfile(self: *Doc, body: []const u8) BuildError!void {
        var lines = std.mem.splitScalar(u8, body, '\n');
        while (lines.next()) |raw_line| {
            const line = std.mem.trimEnd(u8, raw_line, "\r");
            if (!std.mem.startsWith(u8, line, "    ") or (line.len > 4 and line[4] == ' ')) continue;
            const body_line = std.mem.trim(u8, line, " \t");
            const open = std.mem.indexOfScalar(u8, body_line, '(') orelse continue;
            const close = std.mem.indexOfScalar(u8, body_line[open + 1 ..], ')') orelse continue;
            const name = std.mem.trim(u8, body_line[0..open], " \t");
            const version = body_line[open + 1 .. open + 1 + close];
            if (name.len == 0 or std.mem.indexOfScalar(u8, name, ' ') != null) continue;
            try self.addGem(name, version);
        }
    }

    fn importYarn(self: *Doc, body: []const u8) BuildError!void {
        var current: ?[]const u8 = null;
        var lines = std.mem.splitScalar(u8, body, '\n');
        while (lines.next()) |raw_line| {
            const line = std.mem.trimEnd(u8, raw_line, "\r");
            if (line.len == 0 or line[0] == '#') continue;
            const trimmed = std.mem.trim(u8, line, " \t");
            if (std.mem.indexOfScalar(u8, line, '@') != null and std.mem.endsWith(u8, trimmed, ":") and line[0] != ' ') {
                const selector = trimmed[0 .. trimmed.len - 1];
                current = yarnPackageName(selector);
                continue;
            }
            if (std.mem.startsWith(u8, trimmed, "version ") or std.mem.startsWith(u8, trimmed, "version:")) {
                const name = current orelse continue;
                try self.addNpm(name, yarnVersion(trimmed));
            }
        }
    }

    fn importRequirements(self: *Doc, body: []const u8) BuildError!void {
        var lines = std.mem.splitScalar(u8, body, '\n');
        while (lines.next()) |raw_line| {
            var line = std.mem.trim(u8, raw_line, " \t\r");
            if (line.len == 0 or line[0] == '#' or line[0] == '-') continue;
            if (std.mem.indexOf(u8, line, " @ ") != null) continue;
            if (std.mem.indexOfScalar(u8, line, ';')) |semi| line = std.mem.trim(u8, line[0..semi], " \t");
            var i: usize = 0;
            while (i < line.len) : (i += 1) {
                const c = line[i];
                if (!(std.ascii.isAlphanumeric(c) or c == '_' or c == '-' or c == '.')) break;
            }
            if (i == 0) continue;
            const name = line[0..i];
            var rest = line[i..];
            if (rest.len > 0 and rest[0] == '[') {
                const close = std.mem.indexOfScalar(u8, rest, ']') orelse continue;
                rest = rest[close + 1 ..];
            }
            rest = std.mem.trim(u8, rest, " \t");
            if (rest.len == 0) continue;
            try self.addPypi(name, rest);
        }
    }
};

fn flushCargo(doc: *Doc, name: ?[]const u8, version: ?[]const u8, sourced: bool) BuildError!void {
    if (!sourced) return;
    try doc.addCargo(name orelse return, version orelse return);
}

fn looksLikeGoMod(raw: []const u8) bool {
    var lines = std.mem.splitScalar(u8, raw, '\n');
    while (lines.next()) |raw_line| {
        const line = std.mem.trim(u8, raw_line, " \t\r");
        if (line.len == 0) continue;
        return std.mem.startsWith(u8, line, "module ");
    }
    return false;
}

fn looksLikeGemfile(raw: []const u8) bool {
    return std.mem.indexOf(u8, raw, "\n  specs:") != null or std.mem.startsWith(u8, std.mem.trim(u8, raw, " \t\r\n"), "GEM\n") or std.mem.indexOf(u8, raw, "rubygems.org") != null;
}

fn looksLikeYarn(raw: []const u8) bool {
    return std.mem.indexOfScalar(u8, raw, '@') != null and (std.mem.indexOf(u8, raw, "version \"") != null or std.mem.indexOf(u8, raw, "version:") != null);
}

fn looksLikeRequirements(raw: []const u8) bool {
    var lines = std.mem.splitScalar(u8, raw, '\n');
    while (lines.next()) |raw_line| {
        const line = std.mem.trim(u8, raw_line, " \t\r");
        if (line.len == 0 or line[0] == '#' or line[0] == '-') continue;
        if (std.mem.indexOf(u8, line, "==") != null or std.mem.indexOf(u8, line, ">=") != null or std.mem.indexOf(u8, line, "~=") != null) return true;
    }
    return false;
}

fn isPackageJson(obj: std.json.ObjectMap) bool {
    const keys = [_][]const u8{ "dependencies", "devDependencies", "optionalDependencies", "peerDependencies" };
    for (keys) |key| if (objectField(obj, key) != null) return true;
    return false;
}

fn isComposerPlatform(name: []const u8) bool {
    if (std.mem.eql(u8, name, "php") or std.mem.eql(u8, name, "php-64bit") or std.mem.eql(u8, name, "hhvm")) return true;
    const prefixes = [_][]const u8{ "ext-", "lib-", "composer-plugin-api", "composer-runtime-api" };
    for (prefixes) |prefix| if (std.mem.startsWith(u8, name, prefix)) return true;
    return false;
}

fn npmLockName(key: []const u8) ?[]const u8 {
    const marker = "node_modules/";
    const at = std.mem.lastIndexOf(u8, key, marker) orelse return null;
    const rest = key[at + marker.len ..];
    if (rest.len == 0) return null;
    if (rest[0] == '@') {
        const slash = std.mem.indexOfScalar(u8, rest, '/') orelse return null;
        if (std.mem.indexOfScalar(u8, rest[slash + 1 ..], '/')) |next| return rest[0 .. slash + 1 + next];
        return rest;
    }
    if (std.mem.indexOfScalar(u8, rest, '/')) |slash| return rest[0..slash];
    return rest;
}

const Spec = struct { name: []const u8, version: []const u8 };

fn splitNpmSpec(key: []const u8, raw: []const u8) Spec {
    const trimmed = std.mem.trim(u8, raw, " \t\r\n");
    if (!std.mem.startsWith(u8, trimmed, "npm:")) return .{ .name = key, .version = trimmed };
    const spec = trimmed[4..];
    if (spec.len > 0 and spec[0] == '@') {
        const slash = std.mem.indexOfScalar(u8, spec, '/') orelse return .{ .name = spec, .version = "" };
        const at = std.mem.indexOfScalar(u8, spec[slash + 1 ..], '@') orelse return .{ .name = spec, .version = "" };
        const cut = slash + 1 + at;
        return .{ .name = spec[0..cut], .version = spec[cut + 1 ..] };
    }
    if (std.mem.indexOfScalar(u8, spec, '@')) |at| return .{ .name = spec[0..at], .version = spec[at + 1 ..] };
    return .{ .name = spec, .version = "" };
}

fn yarnPackageName(selector: []const u8) ?[]const u8 {
    var s = std.mem.trim(u8, selector, " \t");
    if (std.mem.indexOfScalar(u8, s, ',')) |comma| s = std.mem.trim(u8, s[0..comma], " \t");
    if (s.len >= 2 and s[0] == '"' and s[s.len - 1] == '"') s = s[1 .. s.len - 1];
    if (s.len == 0) return null;
    if (s[0] == '@') {
        const slash = std.mem.indexOfScalar(u8, s, '/') orelse return null;
        const at = std.mem.indexOfScalar(u8, s[slash + 1 ..], '@') orelse return null;
        return s[0 .. slash + 1 + at];
    }
    const at = std.mem.indexOfScalar(u8, s, '@') orelse return null;
    if (at == 0) return null;
    return s[0..at];
}

fn yarnVersion(line: []const u8) []const u8 {
    if (std.mem.indexOfScalar(u8, line, '"')) |quote| {
        const rest = line[quote + 1 ..];
        const end = std.mem.indexOfScalar(u8, rest, '"') orelse return std.mem.trim(u8, rest, " \t");
        return rest[0..end];
    }
    const colon = std.mem.indexOfScalar(u8, line, ':') orelse return "";
    return std.mem.trim(u8, line[colon + 1 ..], " \t");
}

fn spdxPurl(pkg: std.json.ObjectMap) ?[]const u8 {
    const refs = arrayField(pkg, "externalRefs") orelse return null;
    for (refs) |ref| {
        const obj = switch (ref) {
            .object => |obj| obj,
            else => continue,
        };
        const locator = stringField(obj, "referenceLocator") orelse continue;
        if (std.mem.startsWith(u8, locator, "pkg:")) return locator;
    }
    return null;
}

fn purlVersion(purl: []const u8) ?[]const u8 {
    var body = purl;
    if (std.mem.indexOfScalar(u8, body, '?')) |cut| body = body[0..cut];
    if (std.mem.indexOfScalar(u8, body, '#')) |cut| body = body[0..cut];
    const at = std.mem.lastIndexOfScalar(u8, body, '@') orelse return null;
    if (at + 1 >= body.len) return null;
    return body[at + 1 ..];
}

fn xmlText(block: []const u8, tag: []const u8) ?[]const u8 {
    var search_buf: [32]u8 = undefined;
    const open = std.fmt.bufPrint(&search_buf, "<{s}", .{tag}) catch return null;
    const at = std.mem.indexOf(u8, block, open) orelse return null;
    const after = block[at + open.len ..];
    const gt = std.mem.indexOfScalar(u8, after, '>') orelse return null;
    const text_from = after[gt + 1 ..];
    var close_buf: [40]u8 = undefined;
    const close = std.fmt.bufPrint(&close_buf, "</{s}>", .{tag}) catch return null;
    const end = std.mem.indexOf(u8, text_from, close) orelse return null;
    return std.mem.trim(u8, text_from[0..end], " \t\r\n");
}

fn tomlValue(line: []const u8, key: []const u8) ?[]const u8 {
    if (!std.mem.startsWith(u8, line, key)) return null;
    var rest = std.mem.trim(u8, line[key.len..], " \t");
    if (rest.len == 0 or rest[0] != '=') return null;
    rest = std.mem.trim(u8, rest[1..], " \t");
    if (rest.len >= 2 and rest[0] == '"') {
        const end = std.mem.indexOfScalar(u8, rest[1..], '"') orelse return null;
        return rest[1 .. 1 + end];
    }
    const stop = std.mem.indexOfAny(u8, rest, " \t#") orelse rest.len;
    if (stop == 0) return null;
    return rest[0..stop];
}

fn cutComment(raw_line: []const u8) []const u8 {
    var line = std.mem.trim(u8, raw_line, " \t\r");
    if (std.mem.indexOf(u8, line, "//")) |cut| line = std.mem.trim(u8, line[0..cut], " \t");
    return line;
}

fn concreteVersion(raw: []const u8, out: []u8) ?[]const u8 {
    var s = std.mem.trim(u8, raw, " \t\r\n");
    if (s.len == 0) return null;
    const skipped = [_][]const u8{ "workspace:", "file:", "link:", "portal:", "catalog:", "git+", "git:", "github:", "http:", "https:", "patch:" };
    for (skipped) |prefix| if (std.mem.startsWith(u8, s, prefix)) return null;
    if (std.mem.eql(u8, s, "*") or std.mem.eql(u8, s, "latest") or std.mem.eql(u8, s, "x") or std.mem.eql(u8, s, "X")) return null;
    if (std.mem.indexOf(u8, s, "||")) |cut| s = std.mem.trim(u8, s[0..cut], " \t");
    while (s.len > 0) {
        if (std.mem.startsWith(u8, s, ">=") or std.mem.startsWith(u8, s, "<=") or std.mem.startsWith(u8, s, "==") or std.mem.startsWith(u8, s, "~>") or std.mem.startsWith(u8, s, "^=")) {
            s = s[2..];
            continue;
        }
        if (s[0] == '^' or s[0] == '~' or s[0] == '>' or s[0] == '<' or s[0] == '=' or s[0] == ' ') {
            s = s[1..];
            continue;
        }
        break;
    }
    s = std.mem.trim(u8, s, " \t");
    if (s.len >= 2 and s[0] == 'v' and s[1] >= '0' and s[1] <= '9') s = s[1..];
    return writeSemver(s, out);
}

fn looksConcrete(raw: []const u8) bool {
    var out: [160]u8 = undefined;
    const parsed = concreteVersion(raw, &out) orelse return false;
    return std.mem.eql(u8, parsed, std.mem.trim(u8, raw, " \t\r\n"));
}

fn writeSemver(s: []const u8, out: []u8) ?[]const u8 {
    const major_n = digitLen(s, 0) orelse return null;
    var i: usize = major_n;
    var minor: []const u8 = "0";
    var patch: []const u8 = "0";
    if (i < s.len and s[i] == '.') {
        i += 1;
        const minor_n = digitLen(s, i) orelse return null;
        minor = s[i .. i + minor_n];
        i += minor_n;
        if (i < s.len and s[i] == '.') {
            i += 1;
            const patch_n = digitLen(s, i) orelse return null;
            patch = s[i .. i + patch_n];
            i += patch_n;
        }
    }
    if (i < s.len and s[i] == '.') return null;
    var pre: []const u8 = "";
    if (i < s.len and s[i] == '-') {
        const start = i + 1;
        var j = start;
        while (j < s.len) : (j += 1) {
            const c = s[j];
            if (!(std.ascii.isAlphanumeric(c) or c == '.' or c == '-')) break;
        }
        if (j == start) return null;
        pre = s[start..j];
    }
    const major = s[0..major_n];
    const extra: usize = if (pre.len > 0) pre.len + 1 else 0;
    if (major.len + minor.len + patch.len + 2 + extra > out.len) return null;
    var n: usize = 0;
    @memcpy(out[n..][0..major.len], major);
    n += major.len;
    out[n] = '.';
    n += 1;
    @memcpy(out[n..][0..minor.len], minor);
    n += minor.len;
    out[n] = '.';
    n += 1;
    @memcpy(out[n..][0..patch.len], patch);
    n += patch.len;
    if (pre.len > 0) {
        out[n] = '-';
        n += 1;
        @memcpy(out[n..][0..pre.len], pre);
        n += pre.len;
    }
    return out[0..n];
}

fn digitLen(s: []const u8, i: usize) ?usize {
    var n: usize = 0;
    while (i + n < s.len and s[i + n] >= '0' and s[i + n] <= '9') n += 1;
    if (n == 0) return null;
    return n;
}

fn normalizePypi(raw: []const u8, out: []u8) ?[]const u8 {
    if (raw.len == 0 or raw.len > out.len) return null;
    for (raw, 0..) |c, i| {
        out[i] = if (c == '_') std.ascii.toLower('-') else std.ascii.toLower(c);
    }
    return out[0..raw.len];
}

fn appendEncoded(buf: *jsonx.Buf, s: []const u8) Allocator.Error!void {
    const hex = "0123456789ABCDEF";
    for (s) |c| {
        if (isUnreserved(c)) {
            try buf.writeByte(c);
        } else {
            try buf.writeByte('%');
            try buf.writeByte(hex[c >> 4]);
            try buf.writeByte(hex[c & 0xf]);
        }
    }
}

fn isUnreserved(c: u8) bool {
    return std.ascii.isAlphanumeric(c) or c == '-' or c == '.' or c == '_' or c == '~';
}

fn stringField(obj: std.json.ObjectMap, key: []const u8) ?[]const u8 {
    const value = obj.get(key) orelse return null;
    return switch (value) {
        .string => |text| text,
        else => null,
    };
}

fn objectField(obj: std.json.ObjectMap, key: []const u8) ?std.json.ObjectMap {
    const value = obj.get(key) orelse return null;
    return switch (value) {
        .object => |map| map,
        else => null,
    };
}

fn arrayField(obj: std.json.ObjectMap, key: []const u8) ?[]std.json.Value {
    const value = obj.get(key) orelse return null;
    return switch (value) {
        .array => |list| list.items,
        else => null,
    };
}

fn stripBom(body: []const u8) []const u8 {
    if (body.len >= 3 and std.mem.startsWith(u8, body, "\xef\xbb\xbf")) return body[3..];
    return body;
}
