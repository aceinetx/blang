const std = @import("std");
const IR = @import("ir.zig").IR;
const util = @import("util.zig");

fn gen_inst(allocator: std.mem.Allocator, sb: *std.ArrayList(u8), ir: *const IR, source_code: []const u8, source_path: []const u8, id: usize) !void {
    const inst = ir.instructions.items[id];

    const loc = util.exact_location_from_location(source_code, inst.source_index) orelse undefined;
    try sb.print(allocator, "#line {} \"{s}\"\n", .{
        loc.line_number,
        source_path,
    });

    switch (inst.kind) {
        .func => |func_id| {
            const func = ir.functions.items[func_id];

            try sb.print(allocator, "int64_t {s} (", .{func.name});

            for (0..func.arg_count) |i| {
                if (i > 0)
                    try sb.append(allocator, ',');
                try sb.print(allocator, "int64_t a{}", .{i});
            }

            try sb.appendSlice(allocator, ") {\n");

            const block = ir.blocks.items[func.body];
            for (block.items) |it| {
                try gen_inst(allocator, sb, ir, source_code, source_path, it);
            }

            try sb.print(allocator, "}}\n", .{});
        },
        .number => |number| {
            try sb.print(allocator, "int64_t _{} = {};\n", .{ id, number });
        },
        .ret => |inst_id| {
            try sb.print(allocator, "return _{};\n", .{inst_id});
        },
        .global_variable => |gv_id| {
            const gv = ir.global_variables.items[gv_id];

            try sb.print(allocator, "int64_t {s}", .{gv.name});
            if (gv.is_vector)
                try sb.print(allocator, "[{}]", .{gv.vector_size});

            try sb.appendSlice(allocator, "={");

            for (0.., gv.initializers) |i, init_id| {
                const init_inst = ir.instructions.items[init_id];
                if (i > 0) try sb.append(allocator, ',');

                switch (init_inst.kind) {
                    .number => |number| {
                        try sb.print(allocator, "{}", .{number});
                    },
                    else => {
                        @panic("invalid global variable initializer");
                    },
                }
            }

            try sb.appendSlice(allocator, "};\n");
            try sb.print(allocator, "#define _{} (&{s})\n", .{ id, gv.name });
        },
        .alloca => {
            try sb.print(allocator, "int64_t _{}[1] = {{0}};\n", .{id});
        },
        .load => |load_id| {
            try sb.print(allocator, "int64_t _{} = *(int64_t*)_{};\n", .{ id, load_id });
        },
        .string => |string| {
            try sb.print(allocator, "char _{}s[] = {{", .{id});
            for (0.., string) |i, char| {
                if (i > 0)
                    try sb.append(allocator, ',');
                try sb.print(allocator, "{}", .{char});
            }
            try sb.appendSlice(allocator, "};\n");

            try sb.print(allocator, "int64_t _{} = (int64_t)_{0}s;\n", .{id});
        },
        .store => |store| {
            try sb.print(allocator, "int64_t _{} = *(int64_t*)_{} = (int64_t)_{};\n", .{
                id,
                store.destination,
                store.value,
            });
        },
        .binop => |binop| {
            const lhs = binop.lhs;
            const rhs = binop.rhs;
            const op = binop.op.get_char();

            try sb.print(allocator, "int64_t _{} = _{} {c} _{};\n", .{
                id,
                lhs,
                op,
                rhs,
            });
        },
        .arg => |index| {
            try sb.print(allocator, "int64_t _{} = a{};\n", .{
                id,
                index,
            });
        },
        .func_call => |func_call| {
            const func_name = ir.functions.items[ir.instructions.items[func_call.func].kind.func].name;

            try sb.print(allocator, "int64_t _{} = {s}(", .{
                id,
                func_name,
            });

            for (0.., func_call.args) |i, arg| {
                if (i > 0) try sb.append(allocator, ',');
                try sb.print(allocator, "_{}", .{
                    arg,
                });
            }

            try sb.appendSlice(allocator, ");\n");
        },
        else => |other| {
            try sb.print(allocator, "// unhandled {}\n", .{other});
        },
    }
}

pub fn gen(allocator: std.mem.Allocator, ir: *const IR, source_code: []const u8, source_path: []const u8) !std.ArrayList(u8) {
    var sb = std.ArrayList(u8).empty;

    try sb.appendSlice(allocator, "#include <stdint.h>\n");

    for (ir.blocks.items[0].items) |inst_id| {
        try gen_inst(allocator, &sb, ir, source_code, source_path, inst_id);
    }

    return sb;
}
