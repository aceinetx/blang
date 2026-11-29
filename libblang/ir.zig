const std = @import("std");
const ast = @import("ast.zig");

pub const Instruction = struct {
    source_index: usize,
    kind: Kind,

    pub const Tag = enum(u8) {
        func,

        block,

        ret,

        int,

        global_variable,

        number,
    };

    pub const Kind = union(Tag) {
        func: usize,

        // Index to the blocks field of IR
        block: usize,

        ret: usize,

        int: usize,

        // Index to the global_variables field of IR
        global_variable: usize,

        number: i64,
    };
};

pub const IR = struct {
    const Self = @This();

    pub const GlobalVariable = struct {
        name: []const u8,
        initializers: []usize,
        is_vector: bool,
        vector_size: i64,
    };

    allocator: std.mem.Allocator,
    arena: std.heap.ArenaAllocator,
    blocks: std.ArrayList(std.ArrayList(usize)) = .empty,
    strings: std.ArrayList([]const u8) = .empty,
    instructions: std.ArrayList(Instruction) = .empty,
    scopes: std.ArrayList(std.StringHashMap(usize)) = .empty,
    global_variables: std.ArrayList(GlobalVariable) = .empty,
    insert_block: usize = 0,

    pub fn init(allocator: std.mem.Allocator) Self {
        return Self{
            .allocator = allocator,
            .arena = .init(allocator),
        };
    }

    pub fn deinit(self: *Self) void {
        self.global_variables.deinit(self.allocator);

        while (self.scopes.items.len > 0) self.scope_pop();

        self.scopes.deinit(self.allocator);

        self.instructions.deinit(self.allocator);

        for (self.strings.items) |it| {
            self.allocator.free(it);
        }

        self.strings.deinit(self.allocator);

        for (self.blocks.items) |*block| {
            block.deinit(self.allocator);
        }

        self.blocks.deinit(self.allocator);

        self.arena.deinit();
    }

    pub fn dump(self: Self) void {
        std.log.info("Blocks:", .{});
        for (0.., self.blocks.items) |i, block| {
            std.log.info("{d: <5} : {any}", .{ i, block.items });
        }
        std.log.info("Instructions:", .{});
        for (0.., self.instructions.items) |i, instruction| {
            std.log.info("{d: <5} : {}", .{ i, instruction });
        }
    }

    fn add_instruction(self: *Self, instruction: Instruction) !usize {
        try self.instructions.append(
            self.allocator,
            instruction,
        );

        const id = self.instructions.items.len - 1;

        self.blocks.items[self.insert_block].append(id);

        return id;
    }

    fn scope_push(self: *Self) !void {
        try self.scopes.append(self.allocator, .init(self.allocator));
    }

    fn scope_pop(self: *Self) void {
        _ = self.scopes.pop();
    }

    fn gen_node(self: *Self, node: *const ast.Node) !?usize {
        return switch (node.kind) {
            .root => |root| {
                var block = std.ArrayList(usize).empty;
                try self.blocks.append(self.allocator, block);
                const block_id = self.blocks.items.len - 1;

                self.insert_block = block_id;

                for (root) |it| {
                    try block.append(self.allocator, (try self.gen_node(it)).?);
                }

                return try self.add_instruction(.{
                    .source_index = node.location,
                    .kind = .{ .block = block_id },
                });
            },
            .global => |global| {
                var initilizers = try self.arena.allocator().alloc(usize, global.initializers.len);

                for (global.initializers, 0..) |initializer, i| {
                    initilizers[i] = (try self.gen_node(initializer)).?;
                }

                try self.global_variables.append(self.allocator, .{
                    .name = try self.arena.allocator().dupe(u8, global.name),
                    .initializers = initilizers,
                    .is_vector = global.is_vector,
                    .vector_size = global.vector_size,
                });
                const global_variable = self.global_variables.items.len - 1;

                return try self.add_instruction(.{
                    .source_index = node.location,
                    .kind = .{ .global_variable = global_variable },
                });
            },
            .func_def => 0,
            .number => |number| {
                return try self.add_instruction(.{
                    .source_index = node.location,
                    .kind = .{ .number = number },
                });
            },
            else => @panic("todo"),
        };
    }

    pub fn gen(self: *Self, node: *const ast.Node) !?usize {
        try self.scope_push();
        return try self.gen_node(node);
    }
};
