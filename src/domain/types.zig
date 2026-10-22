pub const max_components: usize = 20_000;

pub const Severity = enum {
    critical,
    high,
    medium,
    low,
    unrated,

    pub fn fromScore(score: f64) Severity {
        if (score >= 9.0) return .critical;
        if (score >= 7.0) return .high;
        if (score >= 4.0) return .medium;
        if (score >= 0.1) return .low;
        return .unrated;
    }

    pub fn parse(s: []const u8) ?Severity {
        return std.meta.stringToEnum(Severity, s);
    }

    const std = @import("std");
};

pub const State = enum {
    unset,
    in_triage,
    exploitable,
    false_positive,
    not_affected,
    resolved,

    pub fn parse(s: []const u8) ?State {
        return std.meta.stringToEnum(State, s);
    }

    const std = @import("std");
};

pub const Role = enum {
    operator,
    pipeline,

    pub fn parse(s: []const u8) ?Role {
        return std.meta.stringToEnum(Role, s);
    }

    const std = @import("std");
};

pub const Justification = enum {
    code_not_present,
    code_not_reachable,
    requires_configuration,
    requires_dependency,
    requires_environment,
    protected_by_compiler,
    protected_at_runtime,
    protected_at_perimeter,
    protected_by_mitigating_control,

    pub fn parse(s: []const u8) ?Justification {
        return std.meta.stringToEnum(Justification, s);
    }

    const std = @import("std");
};
