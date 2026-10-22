const std = @import("std");
const cli = @import("depsig").cli;

test "no arguments starts the server and import takes one path" {
    try std.testing.expect(cli.action(&.{"depsig"}) == .serve);
    const one = cli.action(&.{ "depsig", "import", "package.json" });
    switch (one) {
        .import => |path| try std.testing.expectEqualStrings("package.json", path),
        else => return error.UnexpectedAction,
    }
    const stdin_path = cli.action(&.{ "depsig", "import", "-" });
    switch (stdin_path) {
        .import => |path| try std.testing.expectEqualStrings("-", path),
        else => return error.UnexpectedAction,
    }
}

test "import usage and unknown commands are refused" {
    try std.testing.expect(cli.action(&.{ "depsig", "help" }) == .usage);
    try std.testing.expect(cli.action(&.{ "depsig", "import" }) == .@"error");
    try std.testing.expect(cli.action(&.{ "depsig", "import", "a", "b" }) == .@"error");
    try std.testing.expect(cli.action(&.{ "depsig", "serve" }) == .@"error");
}
