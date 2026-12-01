const libblang = @import("libblang");
const std = @import("std");

pub fn main(init: std.process.Init) !void {
    const code =
        \\a 0;
        \\main(argc){
        \\auto x;
        \\auto y x;
        \\return(y);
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
        libblang.pretty_print_diagnostic(init.io, init.gpa, code, parser.diagnostics.location, "{}", .{e}) catch |ee| {
            std.log.err("Error printing diagnostic: {}", .{ee});
        };
        return;
    };

    parser.root.?.print(0);

    var ir = libblang.ir.IR.init(init.gpa);
    defer ir.deinit();

    ir.gen(parser.root.?) catch |e| {
        std.log.err("IR gen failed: {}", .{e});
        std.log.err("At location {}", .{ir.diagnostics.location});
        libblang.pretty_print_diagnostic(init.io, init.gpa, code, ir.diagnostics.location, "{}", .{e}) catch |ee| {
            std.log.err("Error printing diagnostic: {}", .{ee});
        };
        return;
    };

    ir.dump();

    var c_code = try libblang.backends.c.gen(init.gpa, &ir);
    defer c_code.deinit(init.gpa);

    std.log.info("{s}", .{c_code.items});
}
