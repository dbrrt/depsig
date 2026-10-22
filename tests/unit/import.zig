const std = @import("std");
const depsig = @import("depsig");
const bom = depsig.bom;
const importer = depsig.bom_import;
const model = depsig.model;

fn arena() std.heap.ArenaAllocator {
    return .init(std.testing.allocator);
}

fn load(allocator: std.mem.Allocator, body: []const u8) ![]model.Component {
    const imported = try importer.toCycloneDx(allocator, body);
    const document = switch (imported) {
        .document => |text| text,
        .invalid => |message| {
            std.debug.print("{s}\n", .{message});
            return error.UnexpectedInvalid;
        },
    };
    return switch (try bom.parse(allocator, document)) {
        .ok => |items| items,
        .invalid => |message| {
            std.debug.print("{s}\n", .{message});
            return error.UnexpectedInvalid;
        },
    };
}

fn expectPurl(items: []const model.Component, purl: []const u8) !void {
    for (items) |item| {
        if (item.purl) |value| if (std.mem.eql(u8, value, purl)) return;
    }
    std.debug.print("missing {s}\n", .{purl});
    return error.MissingComponent;
}

test "package.json ranges aliases and skips become CycloneDX" {
    var a = arena();
    defer a.deinit();
    const body =
        \\{"name":"app","dependencies":{"left-pad":"^1.0.0","@types/node":"~20.11.0","app-local":"workspace:*","aliased":"npm:left-pad@1.2.3"},"devDependencies":{"typescript":"^5.4.2"}}
    ;
    const imported = try importer.toCycloneDx(a.allocator(), body);
    const document = switch (imported) {
        .document => |text| text,
        .invalid => return error.UnexpectedInvalid,
    };
    try std.testing.expect(std.mem.indexOf(u8, document, "\"bomFormat\":\"CycloneDX\"") != null);
    try std.testing.expect(std.mem.indexOf(u8, document, "\"type\":\"library\"") != null);
    const items = try load(a.allocator(), body);
    try std.testing.expectEqual(@as(usize, 4), items.len);
    try expectPurl(items, "pkg:npm/left-pad@1.0.0");
    try expectPurl(items, "pkg:npm/%40types/node@20.11.0");
    try expectPurl(items, "pkg:npm/left-pad@1.2.3");
    try expectPurl(items, "pkg:npm/typescript@5.4.2");
}

test "package-lock.json uses locked versions" {
    var a = arena();
    defer a.deinit();
    const items = try load(a.allocator(),
        \\{"name":"app","lockfileVersion":3,"packages":{"":{"name":"app","version":"0.1.0"},"node_modules/left-pad":{"version":"1.0.0"},"node_modules/@types/node":{"version":"20.11.0"}}}
    );
    try std.testing.expectEqual(@as(usize, 2), items.len);
    try expectPurl(items, "pkg:npm/left-pad@1.0.0");
    try expectPurl(items, "pkg:npm/%40types/node@20.11.0");
}

test "composer.json skips platform packages and names the version" {
    var a = arena();
    defer a.deinit();
    const items = try load(a.allocator(),
        \\{"name":"acme/app","require":{"php":"^8.2","ext-json":"*","symfony/console":"^6.4"},"require-dev":{"phpunit/phpunit":"10.5.0"}}
    );
    try std.testing.expectEqual(@as(usize, 2), items.len);
    try expectPurl(items, "pkg:composer/symfony/console@6.4.0");
    try expectPurl(items, "pkg:composer/phpunit/phpunit@10.5.0");
}

test "composer.lock strips the v prefix" {
    var a = arena();
    defer a.deinit();
    const items = try load(a.allocator(),
        \\{"content-hash":"abc","packages":[{"name":"symfony/console","version":"v6.4.8"}],"packages-dev":[]}
    );
    try std.testing.expectEqual(@as(usize, 1), items.len);
    try expectPurl(items, "pkg:composer/symfony/console@6.4.8");
}

test "Pipfile.lock and SPDX and an unknown object" {
    var a = arena();
    defer a.deinit();
    const pip = try load(a.allocator(),
        \\{"_meta":{"hash":{"sha256":"abc"}},"default":{"requests":{"version":"==2.31.0"}},"develop":{}}
    );
    try expectPurl(pip, "pkg:pypi/requests@2.31.0");

    const spdx = try load(a.allocator(),
        \\{"spdxVersion":"SPDX-2.3","packages":[{"name":"left-pad","versionInfo":"1.0.0","externalRefs":[{"referenceType":"purl","referenceLocator":"pkg:npm/left-pad@1.0.0"}]}]}
    );
    try std.testing.expectEqual(@as(usize, 1), spdx.len);
    try std.testing.expectEqualStrings("pkg:npm/left-pad@1.0.0", spdx[0].purl.?);

    const unknown = try importer.toCycloneDx(a.allocator(), "{ \"hello\": \"world\" }");
    try std.testing.expect(unknown == .invalid);
}

test "go.mod requirements Cargo.lock Gemfile.lock pom.xml and yarn.lock" {
    var a = arena();
    defer a.deinit();
    const gomod = try load(a.allocator(),
        \\module example.com/app
        \\
        \\go 1.22
        \\
        \\require (
        \\    golang.org/x/mod v0.12.0
        \\    rsc.io/quote v1.5.2 // indirect
        \\)
        \\
        \\exclude golang.org/x/mod v0.11.0
    );
    try std.testing.expectEqual(@as(usize, 2), gomod.len);
    try expectPurl(gomod, "pkg:golang/golang.org/x/mod@0.12.0");
    try expectPurl(gomod, "pkg:golang/rsc.io/quote@1.5.2");

    const req = try load(a.allocator(),
        \\# comment
        \\requests==2.31.0
        \\Left_Pad==1.0.0
        \\-r other.txt
        \\local @ file:///tmp/x
    );
    try std.testing.expectEqual(@as(usize, 2), req.len);
    try expectPurl(req, "pkg:pypi/requests@2.31.0");
    try expectPurl(req, "pkg:pypi/left-pad@1.0.0");

    const cargo = try load(a.allocator(),
        \\[[package]]
        \\name = "app"
        \\version = "0.1.0"
        \\
        \\[[package]]
        \\name = "libc"
        \\version = "0.2.155"
        \\source = "registry+https://github.com/rust-lang/crates.io-index"
    );
    try std.testing.expectEqual(@as(usize, 1), cargo.len);
    try expectPurl(cargo, "pkg:cargo/libc@0.2.155");

    const gems = try load(a.allocator(),
        \\GEM
        \\  remote: https://rubygems.org/
        \\  specs:
        \\    rack (2.2.8)
        \\      uri (>= 0.12.0)
    );
    try std.testing.expectEqual(@as(usize, 1), gems.len);
    try expectPurl(gems, "pkg:gem/rack@2.2.8");

    const pom = try load(a.allocator(),
        \\<project>
        \\  <dependencies>
        \\    <dependency>
        \\      <groupId>org.apache.commons</groupId>
        \\      <artifactId>commons-lang3</artifactId>
        \\      <version>3.12.0</version>
        \\    </dependency>
        \\    <dependency>
        \\      <groupId>org.example</groupId>
        \\      <artifactId>missing</artifactId>
        \\      <version>${ver}</version>
        \\    </dependency>
        \\  </dependencies>
        \\</project>
    );
    try std.testing.expectEqual(@as(usize, 1), pom.len);
    try expectPurl(pom, "pkg:maven/org.apache.commons/commons-lang3@3.12.0");

    const yarn = try load(a.allocator(),
        \\# yarn lockfile v1
        \\
        \\left-pad@^1.0.0:
        \\  version "1.0.0"
        \\
        \\"@types/node@^20.11.0":
        \\  version "20.11.0"
    );
    try std.testing.expectEqual(@as(usize, 2), yarn.len);
    try expectPurl(yarn, "pkg:npm/left-pad@1.0.0");
    try expectPurl(yarn, "pkg:npm/%40types/node@20.11.0");
}

test "CycloneDX is ingested unchanged" {
    var a = arena();
    defer a.deinit();
    const body = "{\"bomFormat\":\"CycloneDX\",\"specVersion\":\"1.6\",\"components\":[{\"name\":\"left-pad\",\"version\":\"1.0.0\",\"purl\":\"pkg:npm/left-pad@1.0.0\"}]}";
    const imported = try importer.toCycloneDx(a.allocator(), body);
    switch (imported) {
        .document => |text| try std.testing.expectEqualStrings(body, text),
        .invalid => return error.UnexpectedInvalid,
    }
}
