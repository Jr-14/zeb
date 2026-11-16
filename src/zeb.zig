const std = @import("std");
const web = @import("web/root.zig");
const decode_uri = web.decode_uri;
const encode_uri = web.encode_uri;

pub const DecodeError = decode_uri.DecodeError;
pub const decodeURIAlloc = decode_uri.decodeURIAlloc;
pub const decodeURIComponentAlloc = decode_uri.decodeURIComponentAlloc;

pub const EncodeError = encode_uri.EncodeError;
pub const encodeURIAlloc = encode_uri.encodeURIAlloc;
pub const encodeURIComponentAlloc = encode_uri.encodeURIComponentAlloc;

const url_bytes_max = 64 * 1024; // 64 KiB per input value.
const usage = "usage: zeb <encode|decode> <uri|uri-component> [value]";

const Command = enum { encode, decode };
const SubCommand = enum { uri, uri_component };

fn parseSubCommand(value: []const u8) ?SubCommand {
    if (std.mem.eql(u8, value, "uri")) return .uri;
    if (std.mem.eql(u8, value, "uri-component")) return .uri_component;
    return null;
}

fn writeValue(
    allocator: std.mem.Allocator,
    writer: *std.Io.Writer,
    command: Command,
    sub_command: SubCommand,
    value: []const u8,
) !void {
    if (value.len > url_bytes_max) return error.InputTooLong;

    const result = try switch (command) {
        .encode => switch (sub_command) {
            .uri => encodeURIAlloc(allocator, value),
            .uri_component => encodeURIComponentAlloc(allocator, value),
        },
        .decode => switch (sub_command) {
            .uri => decodeURIAlloc(allocator, value),
            .uri_component => decodeURIComponentAlloc(allocator, value),
        },
    };
    defer allocator.free(result);

    try writer.writeAll(result);
    try writer.writeByte('\n');
}

fn processInput(
    allocator: std.mem.Allocator,
    reader: *std.Io.Reader,
    writer: *std.Io.Writer,
    command: Command,
    sub_command: SubCommand,
) !void {
    while (true) {
        const line = reader.takeDelimiterInclusive('\n') catch |err| switch (err) {
            error.EndOfStream => {
                const remaining = reader.buffered();
                if (remaining.len > 0) try writeValue(allocator, writer, command, sub_command, remaining);
                reader.tossBuffered();
                return;
            },
            error.StreamTooLong => return error.InputTooLong,
            else => return err,
        };
        var value = line[0 .. line.len - 1];
        if (std.mem.endsWith(u8, value, "\r")) value = value[0 .. value.len - 1];
        try writeValue(allocator, writer, command, sub_command, value);
    }
}

fn fail(io: std.Io, comptime format: []const u8, args: anytype) !noreturn {
    var stderr = std.Io.File.stderr().writerStreaming(io, &.{});
    try stderr.interface.print("error: " ++ format ++ "\n", args);
    std.process.exit(1);
}

fn usageError(io: std.Io, comptime format: []const u8, args: anytype) !noreturn {
    try fail(io, format ++ "\n" ++ usage, args);
}

fn run(init: std.process.Init) !void {
    var args = try std.process.Args.Iterator.initAllocator(
        init.minimal.args,
        init.gpa,
    );
    defer args.deinit();

    _ = args.next(); // First arg is executable path name so we skip it
    const command_arg = args.next() orelse try usageError(init.io, "expected a command: encode or decode", .{});
    const command = std.meta.stringToEnum(Command, command_arg) orelse
        try usageError(init.io, "unknown command '{s}'; expected encode or decode", .{command_arg});
    const mode_arg = args.next() orelse try usageError(init.io, "expected a mode: uri or uri-component", .{});
    const sub_command = parseSubCommand(mode_arg) orelse
        try usageError(init.io, "unknown mode '{s}'; expected uri or uri-component", .{mode_arg});
    var output = std.Io.File.stdout().writerStreaming(init.io, &.{});

    if (args.next()) |value| {
        try writeValue(init.gpa, &output.interface, command, sub_command, value);
        return;
    }

    const stdin = std.Io.File.stdin();
    if (try stdin.isTty(init.io)) try usageError(init.io, "provide a value as an argument or pipe input to stdin", .{});

    var buffer: [url_bytes_max + 2]u8 = undefined; // Allow a maximum-sized value plus CRLF.
    var input = stdin.readerStreaming(init.io, &buffer);
    try processInput(init.gpa, &input.interface, &output.interface, command, sub_command);
}

pub fn main(init: std.process.Init) !void {
    run(init) catch |err| try fail(init.io, "{s}", .{switch (err) {
        error.InputTooLong => "input exceeds the 64 KiB limit",
        error.URIError => "invalid URI input",
        error.InvalidUtf8 => "invalid UTF-8 input",
        error.ReadFailed => "failed to read stdin",
        error.WriteFailed => "failed to write output",
        else => @errorName(err),
    }});
}

test "parseSubCommand uses kebab-case CLI names" {
    try std.testing.expectEqual(SubCommand.uri, parseSubCommand("uri").?);
    try std.testing.expectEqual(SubCommand.uri_component, parseSubCommand("uri-component").?);
    try std.testing.expectEqual(@as(?SubCommand, null), parseSubCommand("uriComponent"));
    try std.testing.expectEqual(@as(?SubCommand, null), parseSubCommand(""));
}

test "writeValue handles every command and mode" {
    const cases = .{
        .{ Command.encode, SubCommand.uri, "hello /world?", "hello%20/world?\n" },
        .{ Command.encode, SubCommand.uri_component, "hello /world?", "hello%20%2Fworld%3F\n" },
        .{ Command.decode, SubCommand.uri, "hello%20%2Fworld%3F", "hello %2Fworld%3F\n" },
        .{ Command.decode, SubCommand.uri_component, "hello%20%2Fworld%3F", "hello /world?\n" },
    };
    inline for (cases) |case| {
        var output: std.Io.Writer.Allocating = .init(std.testing.allocator);
        defer output.deinit();
        try writeValue(std.testing.allocator, &output.writer, case[0], case[1], case[2]);
        try std.testing.expectEqualStrings(case[3], output.written());
    }
}

test "processInput handles line endings, blank lines, and whitespace" {
    const cases = .{
        .{ "", "" },
        .{ "\n", "\n" },
        .{ "hello world\n/\r\nlast?", "hello%20world\n%2F\nlast%3F\n" },
        .{ "\nhello\r\n\r\n", "\nhello\n\n" },
        .{ " \t \n", "%20%09%20\n" },
        .{ "hello\r", "hello%0D\n" },
        .{ "\r\r\n", "%0D\n" },
    };
    inline for (cases) |case| {
        var input: std.Io.Reader = .fixed(case[0]);
        var output: std.Io.Writer.Allocating = .init(std.testing.allocator);
        defer output.deinit();
        try processInput(std.testing.allocator, &input, &output.writer, .encode, .uri_component);
        try std.testing.expectEqualStrings(case[1], output.written());
    }
}

test "processInput decodes each line including an unterminated final line" {
    var input: std.Io.Reader = .fixed("hello%20world\r\n\n%2Fworld%3F");
    var output: std.Io.Writer.Allocating = .init(std.testing.allocator);
    defer output.deinit();
    try processInput(std.testing.allocator, &input, &output.writer, .decode, .uri_component);
    try std.testing.expectEqualStrings("hello world\n\n/world?\n", output.written());
}

test "processInput stops at the first malformed value" {
    var input: std.Io.Reader = .fixed("hello%20world\n%GG\nignored\n");
    var output: std.Io.Writer.Allocating = .init(std.testing.allocator);
    defer output.deinit();
    try std.testing.expectError(error.URIError, processInput(std.testing.allocator, &input, &output.writer, .decode, .uri_component));
    try std.testing.expectEqualStrings("hello world\n", output.written());
}

test "writeValue allows maximum-sized input and expanded output" {
    var value: [url_bytes_max]u8 = undefined;
    @memset(&value, ' ');
    var output: std.Io.Writer.Allocating = .init(std.testing.allocator);
    defer output.deinit();
    try writeValue(std.testing.allocator, &output.writer, .encode, .uri_component, &value);
    try std.testing.expectEqual(url_bytes_max * 3 + 1, output.written().len);
    try std.testing.expectEqual(url_bytes_max, std.mem.count(u8, output.written(), "%20"));
    try std.testing.expectEqual(@as(u8, '\n'), output.written()[output.written().len - 1]);
}

test "processInput rejects oversized values before writing output" {
    var value: [url_bytes_max + 1]u8 = undefined;
    @memset(&value, 'a');
    var input: std.Io.Reader = .fixed(&value);
    var output: std.Io.Writer.Allocating = .init(std.testing.allocator);
    defer output.deinit();
    try std.testing.expectError(error.InputTooLong, processInput(std.testing.allocator, &input, &output.writer, .encode, .uri_component));
    try std.testing.expectEqualStrings("", output.written());
}

test {
    _ = @import("web/root.zig");
}
