const libblang = @import("libblang");
const std = @import("std");

pub fn main(init: std.process.Init) !void {
    const args = try init.minimal.args.toSlice(init.arena.allocator());

    const file_name = args[1];

    const output =
        if (args.len >= 3)
            args[2]
        else
            "a.out";

    const dir = std.Io.Dir.cwd();

    const file_path_full = blk: {
        const file = try dir.openFile(init.io, file_name, .{});
        defer file.close(init.io);

        var filepath_full: [1024]u8 = undefined;
        const size = try file.realPath(init.io, &filepath_full);
        break :blk filepath_full[0..size];
    };

    const code = try dir.readFileAlloc(init.io, file_path_full, init.arena.allocator(), .unlimited);
    std.mem.replaceScalar(u8, code, '\t', ' ');

    var lexer = libblang.lexer.Lexer.init(init.gpa, code);
    defer lexer.deinit();

    var parser = libblang.parser.Parser.init(init.gpa, &lexer);
    defer parser.deinit();

    parser.parse_program() catch |e| {
        std.log.err("Parsing failed: {}", .{e});
        std.log.err("At location {}", .{parser.diagnostics.location});
        std.log.err("Faulty token {}", .{parser.diagnostics.faulty_token});
        libblang.pretty_print_diagnostic(init.io, init.gpa, code, parser.diagnostics.location, .@"error", "{}", .{e}) catch |ee| {
            std.log.err("Error printing diagnostic: {}", .{ee});
        };
        return;
    };

    // parser.root.?.print(0);

    var ir = libblang.ir.IR.init(init.gpa);
    defer ir.deinit();

    ir.gen(parser.root.?) catch |e| {
        libblang.pretty_print_diagnostic(
            init.io,
            init.gpa,
            "",
            0,
            .@"error",
            "{}",
            .{e},
        ) catch {};

        return;
    };

    for (ir.diagnostics.items) |diagnostic| {
        switch (diagnostic.kind) {
            .variable_redefinition => |redef| {
                libblang.pretty_print_diagnostic(
                    init.io,
                    init.gpa,
                    code,
                    diagnostic.location,
                    .@"error",
                    "redefinition of variable {s}",
                    .{redef.name},
                ) catch {};
                libblang.pretty_print_diagnostic(
                    init.io,
                    init.gpa,
                    code,
                    redef.first_defined_at,
                    .note,
                    "first defined at here",
                    .{},
                ) catch {};
            },
            .undeclared_variable => |undecl| {
                libblang.pretty_print_diagnostic(
                    init.io,
                    init.gpa,
                    code,
                    diagnostic.location,
                    .@"error",
                    "undeclared variable {s}",
                    .{undecl},
                ) catch {};
            },
            .cannot_be_lvalue => {
                libblang.pretty_print_diagnostic(
                    init.io,
                    init.gpa,
                    code,
                    diagnostic.location,
                    .@"error",
                    "this cannot be an lvalue",
                    .{},
                ) catch {};
            },
        }
    }

    if (ir.diagnostics.items.len > 0)
        return;

    // ir.dump();

    var c_code = try libblang.backends.c.gen(init.gpa, &ir, code, file_path_full);
    defer c_code.deinit(init.gpa);

    // std.log.info("{s}", .{c_code.items});

    {
        const file = std.Io.Dir.cwd().createFile(init.io, output, .{}) catch unreachable;
        defer file.close(init.io);

        var buffer: [2048]u8 = undefined;
        var writer = file.writer(init.io, &buffer);

        try writer.interface.writeAll(c_code.items);

        try writer.flush();
    }
}
