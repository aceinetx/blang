const std = @import("std");
const IR = @import("ir.zig").IR;
const util = @import("util.zig");

const Context = struct {
    allocator: std.mem.Allocator,
    sb: std.ArrayList(u8),
    ir: *const IR,
    source_code: []const u8,
    source_path: []const u8,
    last_line_directive_line_number: usize = undefined,
};

fn gen_inst(C: *Context, id: usize) !void {
    const inst = C.ir.instructions.items[id];

    const loc = util.exact_location_from_location(C.source_code, inst.source_index) orelse undefined;
    if (C.last_line_directive_line_number != loc.line_number) {
        try C.sb.print(C.allocator, "#line {} \"{s}\"\n", .{
            loc.line_number,
            C.source_path,
        });
        C.last_line_directive_line_number = loc.line_number;
    }

    switch (inst.kind) {
        .func => |func_id| {
            const func = C.ir.functions.items[func_id];

            try C.sb.print(C.allocator, "int64_t {s} (", .{func.name});

            for (0..func.arg_count) |i| {
                if (i > 0)
                    try C.sb.append(C.allocator, ',');
                try C.sb.print(C.allocator, "int64_t a{}", .{i});
            }

            try C.sb.appendSlice(C.allocator, ") {\n");

            const block = C.ir.blocks.items[func.body];
            for (block.items) |it| {
                try gen_inst(C, it);
            }

            try C.sb.print(C.allocator, "}}\n", .{});
        },
        .number => |number| {
            try C.sb.print(C.allocator, "int64_t _{} = {};\n", .{ id, number });
        },
        .ret => |inst_id| {
            try C.sb.print(C.allocator, "return _{};\n", .{inst_id});
        },
        .global_variable => |gv_id| {
            const gv = C.ir.global_variables.items[gv_id];

            try C.sb.print(C.allocator, "int64_t {s}", .{gv.name});
            if (gv.is_vector)
                try C.sb.print(C.allocator, "[{}]", .{gv.vector_size});

            try C.sb.appendSlice(C.allocator, "={");

            for (0.., gv.initializers) |i, init_id| {
                const init_inst = C.ir.instructions.items[init_id];
                if (i > 0) try C.sb.append(C.allocator, ',');

                switch (init_inst.kind) {
                    .number => |number| {
                        try C.sb.print(C.allocator, "{}", .{number});
                    },
                    else => {
                        @panic("invalid global variable initializer");
                    },
                }
            }

            try C.sb.appendSlice(C.allocator, "};\n");
            try C.sb.print(C.allocator, "#define _{} (&{s})\n", .{ id, gv.name });
        },
        .alloca => {
            try C.sb.print(C.allocator, "int64_t _{}[1] = {{0}};\n", .{id});
        },
        .load => |load_id| {
            try C.sb.print(C.allocator, "int64_t _{} = *(int64_t*)_{};\n", .{ id, load_id });
        },
        .string => |string| {
            try C.sb.print(C.allocator, "char _{}s[] = {{", .{id});
            for (0.., string) |i, char| {
                if (i > 0)
                    try C.sb.append(C.allocator, ',');
                try C.sb.print(C.allocator, "{}", .{char});
            }
            try C.sb.appendSlice(C.allocator, "};\n");

            try C.sb.print(C.allocator, "int64_t _{} = (int64_t)_{0}s;\n", .{id});
        },
        .store => |store| {
            try C.sb.print(C.allocator, "int64_t _{} = *(int64_t*)_{} = (int64_t)_{};\n", .{
                id,
                store.destination,
                store.value,
            });
        },
        .binop => |binop| {
            const lhs = binop.lhs;
            const rhs = binop.rhs;
            const op = binop.op.get_char();

            try C.sb.print(C.allocator, "int64_t _{} = _{} {c} _{};\n", .{
                id,
                lhs,
                op,
                rhs,
            });
        },
        .arg => |index| {
            try C.sb.print(C.allocator, "int64_t _{} = a{};\n", .{
                id,
                index,
            });
        },
        .func_call => |func_call| {
            const func_name = C.ir.functions.items[C.ir.instructions.items[func_call.func].kind.func].name;

            try C.sb.print(C.allocator, "int64_t _{} = ((int64_t(*)(", .{
                id,
            });

            for (0..func_call.args.len) |i| {
                if (i > 0) try C.sb.append(C.allocator, ',');
                try C.sb.appendSlice(C.allocator, "int64_t");
            }
            try C.sb.print(C.allocator, "))(void*){s})(", .{
                func_name,
            });

            for (0.., func_call.args) |i, arg| {
                if (i > 0) try C.sb.append(C.allocator, ',');
                try C.sb.print(C.allocator, "_{}", .{
                    arg,
                });
            }

            try C.sb.appendSlice(C.allocator, ");\n");
        },
        else => |other| {
            try C.sb.print(C.allocator, "// unhandled {}\n", .{other});
        },
    }
}

pub fn gen(allocator: std.mem.Allocator, ir: *const IR, source_code: []const u8, source_path: []const u8) !std.ArrayList(u8) {
    var C = Context{
        .allocator = allocator,
        .sb = std.ArrayList(u8).empty,
        .ir = ir,
        .source_code = source_code,
        .source_path = source_path,
    };

    try C.sb.appendSlice(allocator, "#include <stdint.h>\n");

    for (ir.blocks.items[0].items) |inst_id| {
        try gen_inst(&C, inst_id);
    }

    return C.sb;
}
