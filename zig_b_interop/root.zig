const std = @import("std");
const b = @import("b");

pub fn main() void {
    std.log.info("b.foo() = {}", .{b.foo()});
    std.log.info("b.bar() = {}", .{b.bar()});
    std.log.info("b.add(2, 3) = {}", .{b.add(2, 3)});
}

test {
    try std.testing.expectEqual(42, b.foo());
}

test {
    try std.testing.expectEqual(69, b.bar());
}

test {
    try std.testing.expectEqual(12, b.add(5, 7));
}
