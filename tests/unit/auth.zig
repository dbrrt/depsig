const std = @import("std");
const auth = @import("depsig").auth;

test "bearer accepts a case-insensitive prefix and trims the token" {
    const token = auth.bearer("bearer  abc\t").?;
    try std.testing.expectEqualStrings("abc", token);
    try std.testing.expect(auth.bearer("Token abc") == null);
    try std.testing.expect(auth.bearer("Bearer ") == null);
    try std.testing.expect(auth.bearer("Bearer") == null);
}

test "cookie token reads depsig_token and ignores other cookies" {
    const token = auth.cookieToken("theme=light; depsig_token=operator-token; other=1").?;
    try std.testing.expectEqualStrings("operator-token", token);
    try std.testing.expect(auth.cookieToken("theme=light") == null);
    try std.testing.expect(auth.cookieToken("depsig_token=") == null);
}
