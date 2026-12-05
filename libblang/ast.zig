const std = @import("std");

pub const NodeKind = union(enum) {
    root: []const *const Node,
    number: i64,
    global: GlobalVariable,
    func_def: FunctionDefinition,
    ret: ?*const Node,
    block: []const *const Node,
    autovar: []const AutoVar,
    extern_decl: []const []const u8,
    varref: []const u8,
    string: []const u8,
    deref: *const Node,
    assignment: Assignment,
    addrof: *const Node,
    binop: BinOp,
    func_call: FuncCall,

    pub const BinOp = struct {
        lhs: *const Node,
        rhs: *const Node,
        op: Kind,

        pub const Kind = enum {
            const Self = @This();

            add,
            sub,
            mul,
            div,

            pub fn get_char(self: Self) u8 {
                return switch (self) {
                    .add => '+',
                    .sub => '-',
                    .mul => '*',
                    .div => '/',
                };
            }
        };
    };

    pub const GlobalVariable = struct {
        name: []const u8,
        initializers: []const *Node,
        is_vector: bool,
        vector_size: i64,
    };

    pub const FunctionDefinition = struct {
        name: []const u8,
        args: []const []const u8,
        statement: *Node,
    };

    pub const AutoVar = struct {
        name: []const u8 = &.{},
        initializer: ?*const Node = null,
        location: usize = 0,
    };

    pub const Assignment = struct {
        lhs: *const Node,
        rhs: *const Node,
    };

    pub const FuncCall = struct {
        expr: *const Node,
        args: []*const Node,
    };
};

pub const Node = struct {
    kind: NodeKind,
    location: usize,

    fn print_indent(indent: usize) void {
        for (0..indent) |_| {
            std.debug.print("\t", .{});
        }
    }

    pub fn print(self: *const @This(), indent: usize) void {
        Node.print_indent(indent);
        switch (self.kind) {
            .root => {
                std.debug.print("- root\n", .{});
                for (self.kind.root) |it| {
                    it.print(indent + 1);
                }
            },
            .number => {
                std.debug.print("- number {}\n", .{self.kind.number});
            },
            .global => {
                std.debug.print("- global\n", .{});
                Node.print_indent(indent + 1);
                std.debug.print("- name: {s}\n", .{self.kind.global.name});
                Node.print_indent(indent + 1);
                std.debug.print("- initializers:\n", .{});
                for (self.kind.global.initializers) |it| {
                    it.print(indent + 2);
                }
                Node.print_indent(indent + 1);
                std.debug.print("- is_vector: {}\n", .{self.kind.global.is_vector});
                Node.print_indent(indent + 1);
                std.debug.print("- vector_size: {}\n", .{self.kind.global.vector_size});
            },
            .func_def => {
                std.debug.print("- func_def\n", .{});
                Node.print_indent(indent + 1);
                std.debug.print("- name: {s}\n", .{self.kind.func_def.name});
                Node.print_indent(indent + 1);
                std.debug.print("- args:\n", .{});
                for (self.kind.func_def.args) |it| {
                    Node.print_indent(indent + 2);
                    std.debug.print("- {s}\n", .{it});
                }
                Node.print_indent(indent + 1);
                std.debug.print("- statement:\n", .{});
                self.kind.func_def.statement.print(indent + 2);
            },
            .ret => {
                std.debug.print("- ret\n", .{});
                if (self.kind.ret) |expr| {
                    expr.print(indent + 1);
                }
            },
            .block => {
                std.debug.print("- block\n", .{});
                for (self.kind.block) |it| {
                    it.print(indent + 1);
                }
            },
            .autovar => |autovars| {
                std.debug.print("- autovar\n", .{});
                for (autovars) |autovar| {
                    Node.print_indent(indent + 1);
                    std.debug.print("- {s} ", .{autovar.name});

                    if (autovar.initializer != null) autovar.initializer.?.print(0);

                    std.debug.print("\n", .{});
                }
            },
            .extern_decl => |names| {
                std.debug.print("- extern_decl\n", .{});
                for (names) |name| {
                    Node.print_indent(indent + 1);
                    std.debug.print("- {s}\n", .{name});
                }
            },
            .varref => |name| {
                std.debug.print("- varref {s}\n", .{name});
            },
            .string => |value| {
                std.debug.print("- string {s}\n", .{value});
            },
            .deref => |node| {
                std.debug.print("- deref\n", .{});
                node.print(indent + 1);
            },
            .assignment => |assignment| {
                std.debug.print("- assignment\n", .{});
                assignment.lhs.print(indent + 1);
                assignment.rhs.print(indent + 1);
            },
            .addrof => |node| {
                std.debug.print("- addrof\n", .{});
                node.print(indent + 1);
            },
            .binop => |binop| {
                std.debug.print("- binop {c}\n", .{binop.op.get_char()});
                binop.lhs.print(indent + 1);
                binop.rhs.print(indent + 1);
            },
            .func_call => |func_call| {
                std.debug.print("- func_call\n", .{});
                func_call.expr.print(indent + 1);
                for (func_call.args) |arg| {
                    arg.print(indent + 1);
                }
            },
        }
    }
};
