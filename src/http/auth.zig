const std = @import("std");

pub fn tokenHash(token: []const u8) [64]u8 {
    var digest: [32]u8 = undefined;
    std.crypto.hash.sha2.Sha256.hash(token, &digest, .{});
    const hex = "0123456789abcdef";
    var out: [64]u8 = undefined;
    for (digest, 0..) |byte, i| {
        out[i * 2] = hex[byte >> 4];
        out[i * 2 + 1] = hex[byte & 0x0f];
    }
    return out;
}

pub const cookie_name = "depsig_token";

pub fn cookieToken(header: []const u8) ?[]const u8 {
    var it = std.mem.splitScalar(u8, header, ';');
    while (it.next()) |part| {
        const trimmed = std.mem.trim(u8, part, " \t");
        const prefix = cookie_name ++ "=";
        if (!std.mem.startsWith(u8, trimmed, prefix)) continue;
        const token = trimmed[prefix.len..];
        if (token.len == 0) return null;
        return token;
    }
    return null;
}

pub fn bearer(header: []const u8) ?[]const u8 {
    const prefix = "Bearer ";
    if (header.len <= prefix.len) return null;
    if (!std.ascii.eqlIgnoreCase(header[0..prefix.len], prefix)) return null;
    const token = std.mem.trim(u8, header[prefix.len..], " \t");
    if (token.len == 0) return null;
    return token;
}
