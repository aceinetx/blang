const libblang = @import("libblang");
const std = @import("std");

pub fn main(init: std.process.Init) !void {
    const code =
        \\a 0;
        \\main(argc){
        \\auto x;
        \\auto y,x;
        \\return(x);
        \\}
    ;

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

    parser.root.?.print(0);

    var ir = libblang.ir.IR.init(init.gpa);
    defer ir.deinit();

    ir.gen(parser.root.?) catch |e| {
        if (ir.diagnostics.kind) |kind| {
            switch (kind) {
                .variable_redefinition => |redef| {
                    libblang.pretty_print_diagnostic(
                        init.io,
                        init.gpa,
                        code,
                        ir.diagnostics.location,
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
                        ir.diagnostics.location,
                        .@"error",
                        "undeclared variable {s}",
                        .{undecl},
                    ) catch {};
                },
            }
        } else {
            libblang.pretty_print_diagnostic(
                init.io,
                init.gpa,
                code,
                ir.diagnostics.location,
                .@"error",
                "{}",
                .{e},
            ) catch {};
        }
        return;
    };

    ir.dump();

    var c_code = try libblang.backends.c.gen(init.gpa, &ir, code, "<inline>");
    defer c_code.deinit(init.gpa);

    std.log.info("{s}", .{c_code.items});
}
