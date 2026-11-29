const libblang = @import("libblang");
const std = @import("std");

pub fn main(init: std.process.Init) !void {
    var lexer = libblang.lexer.Lexer.init(init.gpa,
        \\a 0;
        \\main(argc){
        \\return(0);
        \\}
    );

    var parser = libblang.parser.Parser.init(init.gpa, &lexer);

    try parser.parse_program();

    lexer.deinit();

    parser.root.?.print(0);

    var ir = libblang.ir.IR.init(init.gpa);

    _ = try ir.gen(parser.root.?);

    parser.deinit();

    ir.dump();

    var code = try libblang.backends.c.gen(init.gpa, &ir);

    ir.deinit();

    std.log.info("{s}", .{code.items});

    code.deinit(init.gpa);
}
