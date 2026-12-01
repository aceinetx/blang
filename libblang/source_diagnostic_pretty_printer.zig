const std = @import("std");
const util = @import("util.zig");

pub const Level = enum {
    @"error",
    note,
};

pub fn pretty_print_diagnostic(io: std.Io, allocator: std.mem.Allocator, code: []const u8, location: usize, level: Level, comptime format: []const u8, args: anytype) !void {
    const message = try allocator.print(format, args);
    defer allocator.free(message);

    var buffer: [512]u8 = undefined;
    var stdout = std.Io.File.stdout();
    var writer = stdout.writer(io, &buffer);
    var interface = &writer.interface;

    const level_string = switch (level) {
        .@"error" => "\x1b[1;91merror\x1b[39m:",
        .note => "\x1b[1;96m note\x1b[39m:",
    };

    try interface.print("{s}\x1b[0m {s}\n", .{ level_string, message });

    const loc = util.exact_location_from_location(code, location) orelse undefined;

    try interface.print("{d: >5} | {s}\n", .{ loc.line_number, loc.line_slice });
    for (0..loc.line_offset + 8) |_| {
        try interface.writeByte(' ');
    }
    _ = try interface.write("^\n");

    try writer.flush();
}
