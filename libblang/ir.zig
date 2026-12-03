const std = @import("std");
const ast = @import("ast.zig");

pub const Instruction = struct {
    source_index: usize,
    kind: Kind,

    pub const Tag = enum(u8) {
        func,

        block,

        ret,

        global_variable,

        number,

        alloca,

        load,

        string,

        store,

        binop,

        arg,

        func_call,
    };

    pub const Kind = union(Tag) {
        // Index to the functions field of IR
        func: usize,

        // Index to the blocks field of IR
        block: usize,

        // Index to the instruction that holds the value to return
        ret: usize,

        // Index to the global_variables field of IR
        global_variable: usize,

        number: i64,

        alloca,

        // Index to the instruction that holds the alloca'd variabale
        load: usize,

        string: []const u8,

        store: Store,

        binop: BinOp,

        arg: usize,

        func_call: FuncCall,

        pub const Store = struct {
            // Index to the instruction that holds the alloca'd variabale
            destination: usize,

            // Index to the instruction that holds the value
            value: usize,
        };

        pub const BinOp = struct {
            // Index to the instruction of lhs value
            lhs: usize,

            // Index to the instruction of rhs value
            rhs: usize,

            op: ast.NodeKind.BinOp.Kind,
        };

        pub const FuncCall = struct {
            // Index to the instruction of the function
            func: usize,

            args: []usize,
        };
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

    pub const Function = struct {
        name: []const u8,
        args: []const []const u8,
        // Index to the blocks field of IR
        body: usize,

        arg_count: usize,
    };

    pub const Diagnostic = struct {
        location: usize,
        kind: Kind,

        pub const Kind = union(enum) {
            variable_redefinition: struct {
                name: []const u8,
                first_defined_at: usize,
            },

            undeclared_variable: []const u8,

            cannot_be_lvalue,
        };
    };

    pub const GenError = error{
        FatalError,
    };

    pub const Variable = struct {
        alloca_instruction: usize,
        definition_source_location: usize,
    };

    allocator: std.mem.Allocator,
    arena: std.heap.ArenaAllocator,
    blocks: std.ArrayList(std.ArrayList(usize)) = .empty,
    strings: std.ArrayList([]const u8) = .empty,
    instructions: std.ArrayList(Instruction) = .empty,
    scopes: std.ArrayList(std.StringHashMap(Variable)) = .empty,
    global_variables: std.ArrayList(GlobalVariable) = .empty,
    functions: std.ArrayList(Function) = .empty,
    insert_block: usize = 0,
    diagnostics: std.ArrayList(Diagnostic) = .empty,

    pub fn init(allocator: std.mem.Allocator) Self {
        return Self{
            .allocator = allocator,
            .arena = .init(allocator),
        };
    }

    pub fn deinit(self: *Self) void {
        self.diagnostics.deinit(self.allocator);

        self.functions.deinit(self.allocator);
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
        std.log.info("GlobalVariables:", .{});
        for (0.., self.global_variables.items) |i, global_variable| {
            std.log.info("{d: <5} : name={s}, initializers={any}, is_vector={}, vector_size={d}", .{
                i,
                global_variable.name,
                global_variable.initializers,
                global_variable.is_vector,
                global_variable.vector_size,
            });
        }
        std.log.info("Functions:", .{});
        for (0.., self.functions.items) |i, function| {
            const args = std.mem.join(self.allocator, ", ", function.args) catch @panic("out of memory");
            defer self.allocator.free(args);

            std.log.info("{d: <5} : name={s}, args=({s}), body={d}", .{
                i,
                function.name,
                args,
                function.body,
            });
        }
    }

    fn add_instruction(self: *Self, instruction: Instruction) !usize {
        try self.instructions.append(
            self.allocator,
            instruction,
        );

        const id = self.instructions.items.len - 1;

        try self.blocks.items[self.insert_block].append(self.allocator, id);

        return id;
    }

    fn scope_push(self: *Self) !void {
        try self.scopes.append(self.allocator, .init(self.allocator));
    }

    fn scope_pop(self: *Self) void {
        var scope = self.scopes.pop().?;
        scope.deinit();
    }

    fn scope_add(self: *Self, name: []const u8, id: usize, location: usize) !void {
        if (self.scope_get_raw(name)) |variable| {
            const diagnostic: Diagnostic = .{
                .location = location,
                .kind = .{ .variable_redefinition = .{
                    .name = try self.arena.allocator().dupe(u8, name),
                    .first_defined_at = variable.definition_source_location,
                } },
            };
            try self.diagnostics.append(self.allocator, diagnostic);

            return;
        }

        var scope = self.scopes.lastPtr().?;

        try scope.put(name, .{
            .alloca_instruction = id,
            .definition_source_location = location,
        });
    }

    fn scope_get_raw(self: *Self, name: []const u8) ?Variable {
        var i = self.scopes.items.len;
        while (i > 0) {
            i -= 1;
            const scope = &self.scopes.items[i];
            if (scope.get(name)) |variable|
                return variable;
        }

        return null;
    }

    fn scope_get(self: *Self, name: []const u8, location: usize) !usize {
        var i = self.scopes.items.len;
        while (i > 0) {
            i -= 1;
            const scope = &self.scopes.items[i];
            if (scope.get(name)) |variable|
                return variable.alloca_instruction;
        }

        const diagnostic: Diagnostic = .{
            .location = location,
            .kind = .{
                .undeclared_variable = try self.arena.allocator().dupe(u8, name),
            },
        };
        try self.diagnostics.append(self.allocator, diagnostic);

        return 0;
    }

    fn throw_cannot_be_lvalue(self: *Self, location: usize) !void {
        const diagnostic: Diagnostic = .{
            .location = location,
            .kind = .cannot_be_lvalue,
        };

        try self.diagnostics.append(self.allocator, diagnostic);
    }

    fn gen_node(self: *Self, node: *const ast.Node, rvalue: bool) !?usize {
        return switch (node.kind) {
            .root => |root| {
                try self.blocks.append(self.allocator, .empty);
                const block_id = self.blocks.items.len - 1;

                self.insert_block = block_id;

                for (root) |it| {
                    _ = try self.gen_node(it, true);
                }

                return null;
            },
            .global => |global| {
                var initializers = try self.arena.allocator().alloc(usize, global.initializers.len);

                for (global.initializers, 0..) |initializer, i| {
                    initializers[i] = (try self.gen_node(initializer, true)).?;
                }

                try self.global_variables.append(self.allocator, .{
                    .name = try self.arena.allocator().dupe(u8, global.name),
                    .initializers = initializers,
                    .is_vector = global.is_vector,
                    .vector_size = global.vector_size,
                });
                const global_variable = self.global_variables.items.len - 1;

                const inst = try self.add_instruction(.{
                    .source_index = node.location,
                    .kind = .{ .global_variable = global_variable },
                });

                try self.scope_add(global.name, inst, node.location);

                return inst;
            },
            .func_def => |function| {
                try self.scope_push();

                try self.blocks.append(self.allocator, .empty);
                const body = self.blocks.items.len - 1;

                const prev_insert_block = self.insert_block;
                self.insert_block = body;

                for (0.., function.args) |i, arg| {
                    const arg_value = try self.add_instruction(.{
                        .source_index = node.location,
                        .kind = .{ .arg = i },
                    });
                    const arg_var = try self.add_instruction(.{
                        .source_index = node.location,
                        .kind = .alloca,
                    });
                    _ = try self.add_instruction(.{
                        .source_index = node.location,
                        .kind = .{ .store = .{
                            .destination = arg_var,
                            .value = arg_value,
                        } },
                    });

                    try self.scope_add(arg, arg_var, node.location);
                }

                switch (function.statement.kind) {
                    .block => |children| {
                        for (children) |child| {
                            _ = try self.gen_node(child, true);
                        }
                    },
                    else => {
                        _ = try self.gen_node(function.statement, true);
                    },
                }

                self.insert_block = prev_insert_block;
                self.scope_pop();

                const args = try self.arena.allocator().alloc([]const u8, function.args.len);
                for (function.args, 0..) |arg, i| {
                    args[i] = try self.arena.allocator().dupe(u8, arg);
                }

                try self.functions.append(self.allocator, .{
                    .name = try self.arena.allocator().dupe(u8, function.name),
                    .args = args,
                    .body = body,
                    .arg_count = function.args.len,
                });
                const func = self.functions.items.len - 1;

                const func_inst = try self.add_instruction(.{
                    .source_index = node.location,
                    .kind = .{ .func = func },
                });

                try self.scope_add(function.name, func_inst, node.location);

                return func_inst;
            },
            .block => |children| {
                try self.blocks.append(self.allocator, std.ArrayList(usize).empty);
                const block_id = self.blocks.items.len - 1;

                const instruction = try self.add_instruction(.{
                    .source_index = node.location,
                    .kind = .{ .block = block_id },
                });

                const prev_insert_block = self.insert_block;
                self.insert_block = block_id;

                for (children) |child| {
                    _ = try self.gen_node(child, true);
                }

                self.insert_block = prev_insert_block;

                return instruction;
            },
            .ret => |expr| {
                const value = (try self.gen_node(expr.?, true)).?;

                _ = try self.add_instruction(.{
                    .source_index = node.location,
                    .kind = .{ .ret = value },
                });

                return null;
            },
            .number => |number| {
                if (!rvalue) {
                    try self.throw_cannot_be_lvalue(node.location);
                }

                return try self.add_instruction(.{
                    .source_index = node.location,
                    .kind = .{ .number = number },
                });
            },
            .autovar => |autovars| {
                for (autovars) |autovar| {
                    const inst = try self.add_instruction(.{
                        .source_index = autovar.location,
                        .kind = .alloca,
                    });

                    try self.scope_add(autovar.name, inst, autovar.location);

                    if (autovar.initializer) |initializer| {
                        const value = try self.gen_node(initializer, true) orelse @panic("invalid initializer");

                        _ = try self.add_instruction(.{
                            .source_index = autovar.location,
                            .kind = .{ .store = .{
                                .destination = inst,
                                .value = value,
                            } },
                        });
                    }
                }

                return null;
            },
            .varref => |name| {
                const index = try self.scope_get(name, node.location);

                if (rvalue) {
                    const inst = try self.add_instruction(.{
                        .source_index = node.location,
                        .kind = .{ .load = index },
                    });

                    return inst;
                } else {
                    return index;
                }
            },
            .string => |value| {
                if (!rvalue) {
                    try self.throw_cannot_be_lvalue(node.location);
                }

                const inst = try self.add_instruction(.{
                    .source_index = node.location,
                    .kind = .{
                        .string = try self.arena.allocator().dupe(u8, value),
                    },
                });

                return inst;
            },
            .deref => |deref| {
                const value = try self.gen_node(deref, true) orelse undefined;

                const inst = try self.add_instruction(.{
                    .source_index = node.location,
                    .kind = .{ .load = value },
                });

                return inst;
            },
            .assignment => |assignment| {
                const lhs = try self.gen_node(assignment.lhs, false) orelse undefined;
                const rhs = try self.gen_node(assignment.rhs, true) orelse undefined;

                const inst = try self.add_instruction(.{
                    .source_index = node.location,
                    .kind = .{ .store = .{
                        .destination = lhs,
                        .value = rhs,
                    } },
                });

                return inst;
            },
            .addrof => |value| {
                const index = try self.gen_node(value, false) orelse undefined;

                return index;
            },
            .binop => |binop| {
                if (!rvalue) {
                    try self.throw_cannot_be_lvalue(node.location);
                }

                const lhs = try self.gen_node(binop.lhs, true) orelse undefined;
                const rhs = try self.gen_node(binop.rhs, true) orelse undefined;

                const inst = try self.add_instruction(.{
                    .source_index = node.location,
                    .kind = .{ .binop = .{
                        .lhs = lhs,
                        .rhs = rhs,
                        .op = binop.op,
                    } },
                });

                return inst;
            },
            .func_call => |func_call| {
                const func = try self.gen_node(func_call.expr, false) orelse undefined;

                const args = try self.arena.allocator().alloc(usize, func_call.args.len);

                for (0.., func_call.args) |i, arg| {
                    const index = try self.gen_node(arg, true) orelse undefined;
                    args[i] = index;
                }

                const inst = try self.add_instruction(.{
                    .source_index = node.location,
                    .kind = .{ .func_call = .{
                        .func = func,
                        .args = args,
                    } },
                });

                return inst;
            },
        };
    }

    pub fn gen(self: *Self, node: *const ast.Node) !void {
        try self.scope_push();
        _ = try self.gen_node(node, true);
    }
};
