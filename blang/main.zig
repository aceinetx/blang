const libblang = @import("libblang");
const std = @import("std");

pub fn main(init: std.process.Init) !void {
    var lexer = libblang.lexer.Lexer.init(init.gpa,
        \\a 0;
        \\main(argc){
        \\auto x;
        \\auto y;
        \\return(y);
        \\}
    );
    defer lexer.deinit();

    var parser = libblang.parser.Parser.init(init.gpa, &lexer);
    defer parser.deinit();

    parser.parse_program() catch |e| {
        std.log.err("Parsing failed: {}", .{e});
        std.log.err("At location {}", .{parser.diagnostics.location});
        std.log.err("Faulty token {}", .{parser.diagnostics.faulty_token});
        return;
    };

    parser.root.?.print(0);

    var ir = libblang.ir.IR.init(init.gpa);
    defer ir.deinit();

    ir.gen(parser.root.?) catch |e| {
        std.log.err("IR gen failed: {}", .{e});
        std.log.err("At location {}", .{ir.diagnostics.location});
        return;
    };

    ir.dump();

    var code = try libblang.backends.c.gen(init.gpa, &ir);

    std.log.info("{s}", .{code.items});

    code.deinit(init.gpa);
}
