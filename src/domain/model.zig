const types = @import("types.zig");

pub const Range = struct {
    introduced: ?[]const u8,
    fixed: ?[]const u8,
};

pub const Affected = struct {
    purl: []const u8,
    versions: []const []const u8,
    ranges: []const Range,
};

pub const RawAdvisory = struct {
    id: []const u8,
    aliases: []const []const u8,
    label: ?types.Severity,
    score: ?f64,
    affected: []const Affected,
    cpes: []const []const u8,
};

pub const Vulnerability = struct {
    id: []const u8,
    aliases: []const []const u8,
    severity: types.Severity,
    affected: []const Affected,
    cpes: []const []const u8,
};

pub const Component = struct {
    identity: []const u8,
    group: ?[]const u8,
    name: []const u8,
    version: []const u8,
    purl: ?[]const u8,
    package_purl: ?[]const u8,
    match_version: []const u8,
    cpe: ?[]const u8,
    internal: bool,
};

pub const DesiredFinding = struct {
    component_identity: []const u8,
    vulnerability_id: []const u8,
    severity: types.Severity,
    aliases: []const []const u8,
};
