const std = @import("std");
const b = @import("b");

pub fn main() void {
    std.log.info("b.foo returned {}", .{b.foo()});
    std.log.info("b.bar returned {}", .{b.bar()});
}
