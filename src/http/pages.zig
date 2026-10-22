const std = @import("std");
const Allocator = std.mem.Allocator;

pub const ProjectRow = struct {
    name: []const u8,
    version: []const u8,
    is_current: bool,
};

const shell_open =
    \\<!DOCTYPE html>
    \\<html lang="en">
    \\<head>
    \\<meta charset="utf-8">
    \\<meta name="viewport" content="width=device-width, initial-scale=1">
    \\<title>
;

const shell_style =
    \\</title>
    \\<style>
    \\body { font: 16px/1.45 ui-sans-serif, system-ui, sans-serif; margin: 3rem auto; max-width: 40rem; color: #1c1917; background: #fafaf9; padding: 0 1rem; }
    \\h1 { font-size: 1.4rem; margin-bottom: 0.25rem; }
    \\p.note { color: #57534e; }
    \\p.error { color: #9f1239; }
    \\label { display: block; margin-top: 1rem; font-weight: 600; }
    \\input { width: 100%; box-sizing: border-box; margin-top: 0.35rem; padding: 0.5rem 0.6rem; font: inherit; }
    \\button { margin-top: 1rem; font: inherit; padding: 0.4rem 0.8rem; }
    \\table { width: 100%; border-collapse: collapse; margin-top: 1rem; }
    \\th, td { text-align: left; padding: 0.45rem 0.4rem; border-bottom: 1px solid #e7e5e4; }
    \\nav { margin-top: 1.5rem; }
    \\</style>
    \\</head>
    \\<body>
;

const shell_close = "</body></html>";

pub fn login(allocator: Allocator, message: ?[]const u8) ![]u8 {
    var buf: std.ArrayList(u8) = .empty;
    errdefer buf.deinit(allocator);
    try open(&buf, allocator, "Sign in · depsig");
    try buf.appendSlice(allocator, "<h1>Sign in</h1><p class=\"note\">Temporary password is <code>test</code>. An API token works too. This browser stores it in a cookie and opens the dashboard.</p>");
    if (message) |text| {
        try buf.appendSlice(allocator, "<p class=\"error\">");
        try escape(&buf, allocator, text);
        try buf.appendSlice(allocator, "</p>");
    }
    try buf.appendSlice(allocator,
        \\<form method="post" action="/login">
        \\<label for="token">Password</label>
        \\<input id="token" name="token" type="password" autocomplete="current-password" required>
        \\<button type="submit">Sign in</button>
        \\</form>
    );
    try buf.appendSlice(allocator, shell_close);
    return buf.toOwnedSlice(allocator);
}

pub fn dashboard(allocator: Allocator, role: []const u8, projects: []const ProjectRow) ![]u8 {
    var buf: std.ArrayList(u8) = .empty;
    errdefer buf.deinit(allocator);
    try open(&buf, allocator, "Dashboard · depsig");
    try buf.appendSlice(allocator, "<h1>Dashboard</h1><p class=\"note\">Signed in as ");
    try escape(&buf, allocator, role);
    try buf.appendSlice(allocator, ".</p>");
    if (projects.len == 0) {
        try buf.appendSlice(allocator, "<p>No project versions yet.</p>");
    } else {
        try buf.appendSlice(allocator, "<table><thead><tr><th>Project</th><th>Version</th><th>Current</th></tr></thead><tbody>");
        for (projects) |project| {
            try buf.appendSlice(allocator, "<tr><td>");
            try escape(&buf, allocator, project.name);
            try buf.appendSlice(allocator, "</td><td>");
            try escape(&buf, allocator, project.version);
            try buf.appendSlice(allocator, "</td><td>");
            try buf.appendSlice(allocator, if (project.is_current) "yes" else "no");
            try buf.appendSlice(allocator, "</td></tr>");
        }
        try buf.appendSlice(allocator, "</tbody></table>");
    }
    try buf.appendSlice(allocator, "<nav><a href=\"/logout\">Sign out</a></nav>");
    try buf.appendSlice(allocator, shell_close);
    return buf.toOwnedSlice(allocator);
}

fn open(buf: *std.ArrayList(u8), allocator: Allocator, title: []const u8) !void {
    try buf.appendSlice(allocator, shell_open);
    try escape(buf, allocator, title);
    try buf.appendSlice(allocator, shell_style);
}

fn escape(buf: *std.ArrayList(u8), allocator: Allocator, text: []const u8) !void {
    for (text) |c| switch (c) {
        '&' => try buf.appendSlice(allocator, "&amp;"),
        '<' => try buf.appendSlice(allocator, "&lt;"),
        '>' => try buf.appendSlice(allocator, "&gt;"),
        '"' => try buf.appendSlice(allocator, "&quot;"),
        else => try buf.append(allocator, c),
    };
}
