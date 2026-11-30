const lexer = @import("lexer.zig");
const Token = @import("token.zig").Token;
const TokenKindTag = @import("token.zig").TokenKindTag;
const std = @import("std");
const ast = @import("ast.zig");

pub const ParserError = error{
    UnexpectedIvalToken,
    UnexpectedIvalListToken,
    UnexpectedAutoVarListToken,
    ExpectedRbracket,
    ExpectedRbrace,
    ExpectedIdentifier,
    ExpectedLparen,
    ExpectedRparen,
    ExpectedSemicolon,
    UnexpectedStatementToken,
    UnexpectedFunctionArgsToken,
    ExpectedIdentifierOrRparen,
    ExpectedNumber,
} || std.mem.Allocator.Error;

pub const Parser = struct {
    pub const Diagnostic = struct {
        location: usize,
        faulty_token: Token,
    };

    allocator: std.mem.Allocator,
    lexer: *lexer.Lexer,
    arena: std.heap.ArenaAllocator,
    root: ?*ast.Node,
    diagnostics: Diagnostic,

    pub fn init(
        allocator: std.mem.Allocator,
        lex: *lexer.Lexer,
    ) @This() {
        return @This(){
            .allocator = allocator,
            .lexer = lex,
            .arena = .init(allocator),
            .root = null,
            .diagnostics = undefined,
        };
    }

    pub fn deinit(self: *Parser) void {
        self.arena.deinit();
    }

    fn create_node(self: *Parser) !*ast.Node {
        return try self.arena.allocator().create(ast.Node);
    }

    fn expect_token(self: *Parser, tag: TokenKindTag, err: ParserError) ParserError!Token {
        const token = self.lexer.next();
        if (token.kind != tag) {
            self.diagnostics.location = token.location;
            self.diagnostics.faulty_token = token;
            return err;
        }
        return token;
    }

    fn parse_constant(self: *Parser) !*ast.Node {
        const token = self.lexer.next();
        switch (token.kind) {
            .number => {
                var node = try self.create_node();
                node.kind = .{ .number = token.kind.number };
                node.location = token.location;
                return node;
            },
            .string_lit => |value| {
                var node = try self.create_node();
                node.kind = .{
                    .string = try self.arena.allocator().dupe(u8, value),
                };
                node.location = token.location;
                return node;
            },
            else => {
                self.diagnostics.location = token.location;
                return ParserError.UnexpectedIvalToken;
            },
        }
    }

    fn parse_ival(self: *Parser) !*ast.Node {
        const token = self.lexer.next();
        switch (token.kind) {
            .number => {
                var node = try self.create_node();
                node.kind = .{ .number = token.kind.number };
                node.location = token.location;
                return node;
            },
            .string_lit => |value| {
                var node = try self.create_node();
                node.kind = .{
                    .string = try self.arena.allocator().dupe(u8, value),
                };
                node.location = token.location;
                return node;
            },
            .identifier => |name| {
                var node = try self.create_node();
                node.kind = .{
                    .varref = try self.arena.allocator().dupe(u8, name),
                };
                node.location = token.location;
                return node;
            },
            else => {
                self.diagnostics.location = token.location;
                return ParserError.UnexpectedIvalToken;
            },
        }
    }

    fn parse_ival_list(self: *Parser, list: *std.ArrayList(*ast.Node)) !void {
        const token = self.lexer.peek();
        switch (token.kind) {
            .semicolon => {},
            else => {
                try list.append(self.allocator, try self.parse_ival());
                const next = self.lexer.next();
                switch (next.kind) {
                    .semicolon => {},
                    .comma => {
                        try self.parse_ival_list(list);
                    },
                    else => {
                        self.diagnostics.location = next.location;
                        return ParserError.UnexpectedIvalListToken;
                    },
                }
            },
        }
    }

    fn parse_function_arguments(self: *Parser, list: *std.ArrayList([]const u8)) !void {
        const token = self.lexer.next();
        switch (token.kind) {
            .rparen => {},
            .identifier => {
                const name = try self.arena.allocator().dupe(u8, token.kind.identifier);
                try list.append(self.allocator, name);

                const next = self.lexer.next();
                switch (next.kind) {
                    .rparen => {},
                    .comma => {
                        try self.parse_function_arguments(list);
                    },
                    else => {
                        self.diagnostics.location = next.location;
                        return ParserError.UnexpectedFunctionArgsToken;
                    },
                }
            },
            else => {
                self.diagnostics.location = token.location;
                return ParserError.ExpectedIdentifierOrRparen;
            },
        }
    }

    fn parse_expression(self: *Parser) !*ast.Node {
        // TODO
        return self.parse_ival();
    }

    fn parse_statement(self: *Parser) !*ast.Node {
        const stmt_token = self.lexer.next();
        switch (stmt_token.kind) {
            .lbrace => {
                const nodes_slice = blk: {
                    var nodes = std.ArrayList(*ast.Node).empty;
                    defer nodes.deinit(self.allocator);
                    while (self.lexer.peek().kind != .rbrace) {
                        try nodes.append(self.allocator, try self.parse_statement());
                    }

                    break :blk try self.arena.allocator().dupe(*const ast.Node, nodes.items);
                };

                _ = try self.expect_token(.rbrace, ParserError.ExpectedRbrace);

                const node = try self.create_node();
                node.* = .{
                    .kind = .{
                        .block = nodes_slice,
                    },
                    .location = stmt_token.location,
                };
                return node;
            },
            .kw_return => {
                _ = try self.expect_token(.lparen, ParserError.ExpectedLparen);
                const expr = try self.parse_expression();
                _ = try self.expect_token(.rparen, ParserError.ExpectedRparen);
                _ = try self.expect_token(.semicolon, ParserError.ExpectedSemicolon);

                const node = try self.create_node();
                node.* = .{
                    .kind = .{
                        .ret = expr,
                    },
                    .location = stmt_token.location,
                };
                return node;
            },
            .kw_auto => {
                var names = std.ArrayList([]const u8).empty;
                defer names.deinit(self.allocator);
                var initializers = std.ArrayList(?*ast.Node).empty;
                defer initializers.deinit(self.allocator);

                while (true) {
                    const name = try self.expect_token(.identifier, ParserError.ExpectedIdentifier);

                    try names.append(
                        self.allocator,
                        try self.arena.allocator().dupe(u8, name.kind.identifier),
                    );

                    var sep = self.lexer.peek();
                    if (sep.kind == .comma) {
                        try initializers.append(self.allocator, null);
                        _ = self.lexer.next();
                        continue;
                    } else if (sep.kind == .semicolon) {
                        try initializers.append(self.allocator, null);
                        break;
                    }

                    const initializer = try self.parse_constant();

                    try initializers.append(self.allocator, initializer);

                    sep = self.lexer.peek();
                    if (sep.kind == .comma) {
                        _ = self.lexer.next();
                        continue;
                    } else if (sep.kind == .semicolon) {
                        break;
                    } else {
                        self.diagnostics.location = sep.location;
                        self.diagnostics.faulty_token = sep;
                        return ParserError.UnexpectedAutoVarListToken;
                    }
                }

                _ = try self.expect_token(.semicolon, ParserError.ExpectedSemicolon);

                const names_moved = try self.arena.allocator().dupe([]const u8, names.items);
                const initializers_moved = try self.arena.allocator().dupe(?*ast.Node, initializers.items);

                const node = try self.create_node();
                node.* = .{
                    .kind = .{
                        .autovar = .{
                            .names = names_moved,
                            .initializers = initializers_moved,
                        },
                    },
                    .location = stmt_token.location,
                };
                return node;
            },
            else => {
                self.diagnostics.location = stmt_token.location;
                return ParserError.ExpectedIdentifier;
            },
        }
    }

    fn parse_definition(self: *Parser) !*ast.Node {
        const name_token = try self.expect_token(.identifier, ParserError.ExpectedIdentifier);
        const name = try self.arena.allocator().dupe(u8, name_token.kind.identifier);

        const is_variable = self.lexer.peek().kind != .lparen;
        if (is_variable) {
            const is_vector = self.lexer.peek().kind == .lbracket;
            var vector_size: i64 = 0;
            if (is_vector) {
                _ = self.lexer.next();

                const vector_size_token = self.lexer.peek();
                switch (vector_size_token.kind) {
                    .number => {
                        vector_size = vector_size_token.kind.number;
                        _ = self.lexer.next();
                    },
                    else => {},
                }

                _ = try self.expect_token(.rbracket, ParserError.ExpectedRbracket);
            }

            var list = std.ArrayList(*ast.Node).empty;
            try self.parse_ival_list(&list);
            const initializers = try self.arena.allocator().dupe(*ast.Node, list.items);
            list.deinit(self.allocator);

            if (vector_size <= 0)
                vector_size = @intCast(initializers.len);

            const node = try self.create_node();
            node.* = .{
                .kind = .{ .global = .{
                    .name = name,
                    .initializers = initializers,
                    .is_vector = is_vector,
                    .vector_size = vector_size,
                } },
                .location = name_token.location,
            };
            return node;
        } else {
            _ = try self.expect_token(.lparen, ParserError.ExpectedLparen);

            var list = std.ArrayList([]const u8).empty;
            try self.parse_function_arguments(&list);
            const args = try self.arena.allocator().dupe([]const u8, list.items);
            list.deinit(self.allocator);

            const statement = try self.parse_statement();

            const node = try self.create_node();
            node.* = .{
                .kind = .{ .func_def = .{
                    .name = name,
                    .args = args,
                    .statement = statement,
                } },
                .location = name_token.location,
            };
            return node;
        }
    }

    pub fn parse_program(self: *Parser) !void {
        _ = self.arena.reset(.free_all);
        try self.lexer.tokenize();

        var nodes = std.ArrayList(*ast.Node).empty;
        errdefer nodes.deinit(self.allocator);

        while (self.lexer.peek().kind != .eof) {
            try nodes.append(self.allocator, try self.parse_definition());
        }
        const nodes_slice = try self.arena.allocator().dupe(*const ast.Node, nodes.items);
        nodes.deinit(self.allocator);

        self.root = try self.arena.allocator().create(ast.Node);
        self.root.?.* = .{
            .kind = .{
                .root = nodes_slice,
            },
            .location = 0,
        };
    }
};
