const std = @import("std");
const types = @import("types.zig");

pub const Decision = struct {
    state: types.State,
    justification: ?types.Justification,
    note: ?[]const u8,
};

pub fn decide(
    state: types.State,
    justification: ?types.Justification,
    note: ?[]const u8,
) error{InvalidTriage}!Decision {
    const trimmed = std.mem.trim(u8, note orelse "", " \t\r\n");
    const kept: ?[]const u8 = if (trimmed.len == 0) null else trimmed;
    return switch (state) {
        .not_affected => if (justification == null) error.InvalidTriage else .{
            .state = state,
            .justification = justification,
            .note = kept,
        },
        .false_positive => if (kept == null) error.InvalidTriage else .{
            .state = state,
            .justification = null,
            .note = kept,
        },
        else => .{
            .state = state,
            .justification = null,
            .note = kept,
        },
    };
}
