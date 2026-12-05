const std = @import("std");
const IR = @import("IR.zig");
const testing = @import("testing.zig");

const Self = @This();

const Error = error{
    SymbolLookupFailed,
    UnhandledInstruction,
    OutOfVariables,
} || std.mem.Allocator.Error;

const BlockContext = struct {
    variables: []i64 = &.{},
    next_variable_index: usize = 0,

    pub fn alloca(self: *BlockContext) ?*i64 {
        if (self.next_variable_index >= self.variables.len) return null;

        defer self.next_variable_index += 1;
        return &self.variables[self.next_variable_index];
    }
};

const FunctionContext = struct {
    args: []i64 = &.{},
};

allocator: std.mem.Allocator,
ir: *const IR,
return_value: i64 = undefined,
value_storage: std.AutoHashMap(usize, i64),
options: struct {
    max_variables_in_a_block: usize = 128,
} = .{},

pub fn init(allocator: std.mem.Allocator, ir: *const IR) Self {
    return .{
        .allocator = allocator,
        .ir = ir,
        .value_storage = .init(allocator),
    };
}

pub fn deinit(self: *Self) void {
    self.value_storage.deinit();
}

fn lookupFunction(self: *Self, name: []const u8) ?IR.Function {
    for (self.ir.functions.items) |function| {
        if (std.mem.eql(u8, function.name, name)) return function;
    }
    return null;
}

fn executeInst(self: *Self, inst_id: usize, block_context: *BlockContext, function_context: ?*FunctionContext) Error!void {
    const inst = self.ir.instructions.items[inst_id];

    // std.debug.print("{}: {}\n", .{ inst_id, inst });
    switch (inst.kind) {
        .number => |number| {
            try self.value_storage.put(inst_id, number);
        },
        .arg => |index| {
            const value = function_context.?.args[index];
            try self.value_storage.put(inst_id, value);
        },
        .ret => |id| {
            const value = self.value_storage.get(id) orelse undefined;
            self.return_value = value;
        },
        .alloca => {
            const ptr = block_context.alloca() orelse return Error.OutOfVariables;
            try self.value_storage.put(inst_id, @bitCast(@intFromPtr(ptr)));
        },
        .store => |store| {
            const ptr: *i64 = blk: {
                const ptr: usize = @bitCast(self.value_storage.get(store.destination) orelse undefined);
                // std.debug.print("{}\n", .{ptr});
                break :blk @ptrFromInt(ptr);
            };

            const value = self.value_storage.get(store.value) orelse undefined;

            ptr.* = value;

            // std.debug.print("stored {}\n", .{value});

            try self.value_storage.put(inst_id, value);
        },
        .load => |load| {
            const ptr: *i64 = blk: {
                const ptr: usize = @bitCast(self.value_storage.get(load) orelse undefined);
                // std.debug.print("{}\n", .{ptr});
                break :blk @ptrFromInt(ptr);
            };

            try self.value_storage.put(inst_id, ptr.*);

            // std.debug.print("loaded {}\n", .{ptr.*});
        },
        .func => |func| {
            try self.value_storage.put(inst_id, @bitCast(func));
        },
        .func_call => |func_call| {
            const ptr_int: usize = @bitCast(self.value_storage.get(func_call.func) orelse undefined);
            const ptr: ?*anyopaque = @ptrFromInt(ptr_int);
            const fnptr: ?*const fn (...) callconv(.c) i64 = @ptrCast(ptr);

            _ = fnptr;

            if (ptr_int < self.ir.functions.items.len) {
                // it's an interpreter function

                var loaded_args = try self.allocator.alloc(i64, func_call.args.len);
                defer self.allocator.free(loaded_args);

                for (0.., func_call.args) |i, id| {
                    loaded_args[i] = self.value_storage.get(id) orelse undefined;
                }

                try self.executeFunction(ptr_int, loaded_args);
                try self.value_storage.put(inst_id, self.return_value);
            } else {
                // it's an external function
                @panic("todo");
            }
        },
        .binop => |binop| {
            const lhs = self.value_storage.get(binop.lhs) orelse undefined;
            const rhs = self.value_storage.get(binop.rhs) orelse undefined;

            try self.value_storage.put(inst_id, switch (binop.op) {
                .add => lhs + rhs,
                .sub => lhs - rhs,
                .mul => lhs * rhs,
                .div => @divTrunc(lhs, rhs),
            });
        },
        else => {
            std.debug.print("UnhandledInstruction kind {}\n", .{inst.kind});
            return Error.UnhandledInstruction;
        },
    }
}

fn executeBlock(self: *Self, block_id: usize, function_context: ?*FunctionContext) !void {
    var context = BlockContext{};
    context.variables = try self.allocator.alloc(i64, self.options.max_variables_in_a_block);
    defer self.allocator.free(context.variables);

    const block = self.ir.blocks.items[block_id];
    for (block.items) |inst_id| {
        try self.executeInst(inst_id, &context, function_context);
    }
}

fn executeFunction(self: *Self, func_id: usize, args: []const i64) !void {
    const func = self.ir.functions.items[func_id];

    var context = FunctionContext{};
    context.args = try self.allocator.alloc(i64, func.args.len);
    defer self.allocator.free(context.args);

    @memcpy(context.args, args);

    try self.executeBlock(func.body, &context);
}

pub fn executeMain(self: *Self) !void {
    try self.executeBlock(0, null);

    const main = self.lookupFunction("main") orelse return Error.SymbolLookupFailed;
    try self.executeBlock(main.body, null);
}

test {
    var ir = try testing.compile_easy(std.testing.allocator,
        \\main(){
        \\auto x 68;
        \\auto p;
        \\p = &x;
        \\*p = 69;
        \\return(*p);
        \\}
    );
    defer ir.deinit();

    var interp = Self.init(std.testing.allocator, &ir);
    defer interp.deinit();

    try interp.executeMain();

    try std.testing.expectEqual(69, interp.return_value);
}

test {
    var ir = try testing.compile_easy(std.testing.allocator,
        \\add(x, y){
        \\return(x + y);
        \\}
        \\
        \\main(){
        \\auto x, y;
        \\x = add(23, add(23, 23));
        \\y = &x;
        \\return(*y);
        \\}
    );
    defer ir.deinit();

    var interp = Self.init(std.testing.allocator, &ir);
    defer interp.deinit();

    try interp.executeMain();

    try std.testing.expectEqual(69, interp.return_value);
}

test {
    var ir = try testing.compile_easy(std.testing.allocator,
        \\deref(p){
        \\return(*p);
        \\}
        \\
        \\main(){
        \\auto x 69;
        \\return(deref(&x));
        \\}
    );
    defer ir.deinit();

    var interp = Self.init(std.testing.allocator, &ir);
    defer interp.deinit();

    try interp.executeMain();

    try std.testing.expectEqual(69, interp.return_value);
}
