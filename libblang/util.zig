const std = @import("std");

pub fn strcmp(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;

    return std.mem.eql(u8, a, b);
}

pub const ExactLocation = struct {
    line_start: usize,
    line_end: usize,
    line_offset: usize,
    line_number: usize,
    line_slice: []const u8,
};

pub fn exact_location_from_location(s: []const u8, location: usize) ?ExactLocation {
    var lines = std.mem.splitAny(u8, s, "\n");
    var line_number: usize = 1;
    while (lines.next()) |line| {
        const start = line.ptr - s.ptr;
        const end = start + line.len;

        if (location >= start and location <= end) {
            const line_offset = location - start;

            return .{
                .line_start = start,
                .line_end = end,
                .line_offset = line_offset,
                .line_number = line_number,
                .line_slice = line,
            };
        }

        line_number += 1;
    }

    return null;
}
