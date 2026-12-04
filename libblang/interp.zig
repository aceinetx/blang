const std = @import("std");
const IR = @import("IR.zig");

pub const Interpreter = struct {
    const Self = @This();

    allocator: std.mem.Allocator,
    ir: *IR,
    pc_block: usize = undefined,
    pc_block_index: usize = undefined,

    pub fn init(allocator: std.mem.Allocator, ir: IR) void {
        return .{
            .allocator = allocator,
            .ir = ir,
        };
    }

    pub fn deinit(self: *Self) void {
        _ = self;
    }
};

test {}
