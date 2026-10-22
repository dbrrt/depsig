const std = @import("std");
const Allocator = std.mem.Allocator;
const bom_import = @import("bom/import.zig");

const max_manifest: usize = 32 * 1024 * 1024;

pub const Action = union(enum) {
    serve,
    import: []const u8,
    usage,
    @"error": []const u8,
};

pub fn action(argv: []const []const u8) Action {
    if (argv.len <= 1) return .serve;
    const command = argv[1];
    if (std.mem.eql(u8, command, "help") or std.mem.eql(u8, command, "--help") or std.mem.eql(u8, command, "-h")) return .usage;
    if (!std.mem.eql(u8, command, "import")) return .{ .@"error" = "unknown command\n" ++ usage_text };
    if (argv.len == 2) return .{ .@"error" = "usage: depsig import <manifest>\n" };
    if (argv.len > 3) return .{ .@"error" = "usage: depsig import <manifest>\n" };
    if (std.mem.eql(u8, argv[2], "--help") or std.mem.eql(u8, argv[2], "-h")) return .usage;
    return .{ .import = argv[2] };
}

pub const usage_text =
    \\depsig import <manifest>
    \\
    \\Read a manifest and print CycloneDX JSON. The file may be package.json,
    \\package-lock.json, yarn.lock, composer.json, composer.lock, Pipfile.lock,
    \\SPDX JSON, go.mod, requirements.txt, Cargo.lock, Gemfile.lock, pom.xml,
    \\or CycloneDX JSON. Use - to read stdin.
    \\
;

/// Print CycloneDX for the manifest at `path`. `-` reads stdin. Returns a process status.
pub fn importFile(allocator: Allocator, io: std.Io, path: []const u8) u8 {
    const body = readAll(allocator, io, path) catch |err| {
        const message: []const u8 = switch (err) {
            error.FileNotFound => "manifest not found\n",
            error.StreamTooLong => "manifest is larger than 32MB\n",
            error.ReadFailed => "cannot read manifest\n",
        };
        writeAll(io, .stderr, message) catch {};
        return 1;
    };
    defer allocator.free(body);
    var arena = std.heap.ArenaAllocator.init(allocator);
    defer arena.deinit();
    const imported = bom_import.toCycloneDx(arena.allocator(), body) catch {
        writeAll(io, .stderr, "out of memory\n") catch {};
        return 1;
    };
    switch (imported) {
        .invalid => |message| {
            writeAll(io, .stderr, message) catch {};
            writeAll(io, .stderr, "\n") catch {};
            return 1;
        },
        .document => |text| {
            writeAll(io, .stdout, text) catch return 1;
            writeAll(io, .stdout, "\n") catch return 1;
            return 0;
        },
    }
}

const ReadError = error{ FileNotFound, StreamTooLong, ReadFailed };

fn readAll(allocator: Allocator, io: std.Io, path: []const u8) ReadError![]u8 {
    if (std.mem.eql(u8, path, "-")) {
        var buffer: [8192]u8 = undefined;
        var reader = std.Io.File.stdin().readerStreaming(io, &buffer);
        return reader.interface.allocRemaining(allocator, .limited(max_manifest)) catch |err| switch (err) {
            error.StreamTooLong => error.StreamTooLong,
            else => error.ReadFailed,
        };
    }
    return std.Io.Dir.cwd().readFileAlloc(io, path, allocator, .limited(max_manifest)) catch |err| switch (err) {
        error.FileNotFound => error.FileNotFound,
        error.StreamTooLong => error.StreamTooLong,
        else => error.ReadFailed,
    };
}

fn writeAll(io: std.Io, which: enum { stdout, stderr }, bytes: []const u8) !void {
    const file = switch (which) {
        .stdout => std.Io.File.stdout(),
        .stderr => std.Io.File.stderr(),
    };
    try file.writeStreamingAll(io, bytes);
}
