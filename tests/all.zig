test {
    _ = @import("unit/identity.zig");
    _ = @import("unit/version.zig");
    _ = @import("unit/catalog.zig");
    _ = @import("unit/triage.zig");
    _ = @import("unit/cyclonedx.zig");
    _ = @import("unit/import.zig");
    _ = @import("unit/cli.zig");
    _ = @import("unit/osv.zig");
    _ = @import("unit/auth.zig");
    _ = @import("integration/portfolio.zig");
    _ = @import("integration/findings.zig");
    _ = @import("integration/triage.zig");
    _ = @import("integration/catalog_refresh.zig");
    _ = @import("integration/projects.zig");
    _ = @import("integration/credentials.zig");
    _ = @import("integration/match.zig");
    _ = @import("integration/login.zig");
    _ = @import("integration/osv.zig");
}
