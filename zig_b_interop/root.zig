const std = @import("std");
const b = @import("b");

pub fn main() void {
    std.log.info("b.foo() = {}", .{b.foo()});
    std.log.info("b.bar() = {}", .{b.bar()});
    std.log.info("b.add(2, 3) = {}", .{b.add(2, 3)});
}
