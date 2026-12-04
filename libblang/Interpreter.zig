const std = @import("std");
const IR = @import("IR.zig");
const testing = @import("testing.zig");

const Self = @This();

const Error = error{
    SymbolLookupFailed,
    UnhandledInstruction,
};

const Value = extern union {
    function: usize,
    value: i64,
    ptr: *anyopaque,
};

allocator: std.mem.Allocator,
ir: *const IR,
return_value: Value = .{ .value = 0 },
value_storage: std.AutoHashMap(usize, *Value),

pub fn init(allocator: std.mem.Allocator, ir: *const IR) Self {
    return .{
        .allocator = allocator,
        .ir = ir,
        .value_storage = .init(allocator),
    };
}

pub fn deinit(self: *Self) void {
    var iter = self.value_storage.valueIterator();
    while (iter.next()) |v| {
        self.allocator.destroy(v.*);
    }

    self.value_storage.deinit();
}

fn lookupFunction(self: *Self, name: []const u8) ?IR.Function {
    for (self.ir.functions.items) |function| {
        if (std.mem.eql(u8, function.name, name)) return function;
    }
    return null;
}

fn value_store(self: *Self, id: usize, value: Value) !void {
    if (self.value_storage.contains(id)) {
        self.allocator.destroy(self.value_storage.fetchRemove(id).?.value);
    }

    const value_alloc = try self.allocator.create(Value);
    value_alloc.* = value;

    try self.value_storage.put(id, value_alloc);
}

fn executeInst(self: *Self, inst_id: usize) !void {
    const inst = self.ir.instructions.items[inst_id];

    std.debug.print("{}: {}\n", .{ inst_id, inst });
    switch (inst.kind) {
        .number => |number| {
            const value = try self.allocator.create(Value);
            value.* = .{ .value = number };
            try self.value_storage.put(inst_id, value);
        },
        .ret => |id| {
            const value = self.value_storage.get(id) orelse undefined;
            self.return_value = value.*;
        },
        .alloca => {
            try self.value_store(inst_id, .{ .value = 0 });
        },
        .store => |store| {
            const ptr: *i64 = blk: {
                const ptr = self.value_storage.get(store.destination) orelse undefined;
                break :blk @ptrCast(@alignCast(ptr));
            };

            const value = self.value_storage.get(store.value) orelse undefined;

            ptr.* = value.value;

            try self.value_store(inst_id, value.*);
        },
        .load => |load| {
            const ptr: *i64 = blk: {
                const ptr = self.value_storage.get(load) orelse undefined;
                break :blk @ptrCast(@alignCast(ptr));
            };

            const value = try self.allocator.create(Value);
            value.* = .{ .value = ptr.* };

            try self.value_storage.put(inst_id, value);
        },
        else => {
            std.debug.print("UnhandledInstruction kind {}\n", .{inst.kind});
            return Error.UnhandledInstruction;
        },
    }
}

fn executeBlock(self: *Self, block_id: usize) !void {
    const block = self.ir.blocks.items[block_id];
    for (block.items) |inst_id| {
        try self.executeInst(inst_id);
    }
}

pub fn executeMain(self: *Self) !void {
    const main = self.lookupFunction("main") orelse return Error.SymbolLookupFailed;
    try self.executeBlock(main.body);
}

test {
    var ir = try testing.compile_easy(std.testing.allocator,
        \\main(){
        \\auto x 69;
        \\auto p;
        \\p = &x;
        \\*p = 68;
        \\return(*p);
        \\}
    );
    defer ir.deinit();

    var interp = Self.init(std.testing.allocator, &ir);
    defer interp.deinit();

    try interp.executeMain();

    std.debug.print("{}\n", .{interp.return_value});
    try std.testing.expectEqual(69, interp.return_value.value);
}
