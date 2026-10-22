const std = @import("std");
const triage = @import("depsig").triage;

test "not affected requires a justification and false positive requires a note" {
    try std.testing.expectError(error.InvalidTriage, triage.decide(.not_affected, null, null));
    try std.testing.expectError(error.InvalidTriage, triage.decide(.false_positive, null, "  "));
    const kept = try triage.decide(.not_affected, .code_not_present, " optional ");
    try std.testing.expectEqualStrings("optional", kept.note.?);
    const cleared = try triage.decide(.exploitable, .code_not_present, null);
    try std.testing.expect(cleared.justification == null);
    const unset = try triage.decide(.unset, null, null);
    try std.testing.expectEqual(unset.state, .unset);
}
