const std = @import("std");

pub const Lexer = @import("Lexer.zig");
pub const Token = @import("Token.zig");
pub const Parser = @import("Parser.zig");
pub const IR = @import("IR.zig");
pub const backends = struct {
    pub const c = @import("backend_c.zig");
};
pub const pretty_print_diagnostic = @import("source_diagnostic_pretty_printer.zig").pretty_print_diagnostic;
pub const interp = @import("interp.zig");
pub const testing = @import("testing.zig");

test {
    std.testing.refAllDecls(Lexer);
    std.testing.refAllDecls(Token);
    std.testing.refAllDecls(Parser);
    std.testing.refAllDecls(IR);
    std.testing.refAllDecls(backends);
    std.testing.refAllDecls(interp);
}
