const std = @import("std");
const IR = @import("IR.zig");
const Lexer = @import("Lexer.zig");
const Parser = @import("Parser.zig");

pub fn compile_easy(allocator: std.mem.Allocator, code: []const u8) !IR.IR {
    var lexer = Lexer.init(allocator, code);
    defer lexer.deinit();

    var parser = Parser.init(allocator, &lexer);
    defer parser.deinit();

    try parser.parse_program();

    var ir = IR.init(allocator);
    defer ir.deinit();

    try ir.gen(parser.root.?);

    return ir;
}
