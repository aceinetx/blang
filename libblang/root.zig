const std = @import("std");

pub const lexer = @import("lexer.zig");
pub const token = @import("token.zig");
pub const parser = @import("parser.zig");
pub const ir = @import("ir.zig");
pub const backends = struct {
    pub const c = @import("backend_c.zig");
};
pub const pretty_print_diagnostic = @import("source_diagnostic_pretty_printer.zig").pretty_print_diagnostic;

test {
    std.testing.refAllDecls(lexer);
    std.testing.refAllDecls(token);
    std.testing.refAllDecls(parser);
    std.testing.refAllDecls(ir);
    std.testing.refAllDecls(backends);
}
