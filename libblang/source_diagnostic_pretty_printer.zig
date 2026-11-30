const std = @import("std");

pub fn pretty_print_diagnostic(io: std.Io, allocator: std.mem.Allocator, code: []const u8, location: usize, comptime format: []const u8, args: anytype) !void {
    const message = try allocator.print(format, args);
    defer allocator.free(message);

    var buffer: [512]u8 = undefined;
    var stdout = std.Io.File.stdout();
    var writer = stdout.writer(io, &buffer);
    var interface = &writer.interface;

    var lines = std.mem.splitAny(u8, code, "\n");

    try interface.print("error: {s}\n", .{message});

    var line_number: usize = 1;
    while (lines.next()) |line| {
        const start = line.ptr - code.ptr;
        const end = start + line.len;

        if (location >= start and location <= end) {
            const line_offset = location - start;

            try interface.print("{d: >5} | {s}\n", .{ line_number, line });
            for (0..line_offset + 8) |_| {
                try interface.writeByte(' ');
            }
            _ = try interface.write("^\n");
        }

        line_number += 1;
    }

    try writer.flush();
}
