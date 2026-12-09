const std = @import("std");
const vt = @import("ghostty-vt");
pub const panic = std.debug.FullPanic(leopardPanic);

fn leopardPanic(msg: []const u8, _: ?usize) noreturn {
    _ = write(2, msg.ptr, msg.len);
    @trap();
}
pub const std_options: std.Options = .{ .logFn = leopardLog, .page_size_min = 4096, .page_size_max = 4096 };
extern "c" fn write(fd: c_int, bytes: [*]const u8, len: usize) isize;

fn leopardLog(comptime level: std.log.Level, comptime scope: @Type(.enum_literal), comptime format: []const u8, args: anytype) void {
    var buf: [2048]u8 = undefined;
    const line = std.fmt.bufPrint(&buf, @tagName(level) ++ "(" ++ @tagName(scope) ++ "): " ++ format ++ "\n", args) catch return;
    _ = write(2, line.ptr, line.len);
}

const Session = struct {
    term: vt.Terminal,
    stream: @TypeOf(vt.Terminal.vtStream(@as(*vt.Terminal, undefined))),
    text: []const u8 = "",
};
const alloc = std.heap.c_allocator;
export fn vt_open(cols: u16, rows: u16) ?*Session {
    const session = alloc.create(Session) catch return null;
    session.term = vt.Terminal.init(alloc, .{ .cols = cols, .rows = rows }) catch {
        alloc.destroy(session);
        return null;
    };
    session.stream = session.term.vtStream();
    session.text = "";
    return session;
}
export fn vt_close(s: *Session) void {
    alloc.free(s.text);
    s.stream.deinit();
    s.term.deinit(alloc);
    alloc.destroy(s);
}
export fn vt_feed(s: *Session, data: [*]const u8, len: usize) bool {
    s.stream.nextSlice(data[0..len]) catch return false;
    return true;
}
export fn vt_text(s: *Session, len: *usize) ?[*]const u8 {
    const text = s.term.plainString(alloc) catch return null;
    alloc.free(s.text);
    s.text = text;
    len.* = text.len;
    return text.ptr;
}
export fn vt_cursor(s: *Session, col: *u16, row: *u16) bool {
    col.* = s.term.screens.active.cursor.x;
    row.* = s.term.screens.active.cursor.y;
    return s.term.modes.get(.cursor_visible);
}

export fn vt_row_wraps(s: *Session, row: u16) bool {
    const pin = s.term.screens.active.pages.pin(.{ .viewport = .{ .y = row } }) orelse return false;
    return pin.rowAndCell().row.wrap;
}

fn rgb24(color: vt.color.RGB) u32 {
    return (@as(u32, color.r) << 16) | (@as(u32, color.g) << 8) | color.b;
}

export fn vt_colors(s: *Session, x: u16, y: u16, fg: *u32, bg: *u32) u16 {
    const pin = s.term.screens.active.pages.pin(.{ .viewport = .{ .x = x, .y = y } }) orelse return 1;
    const page = &pin.node.data;
    const cell = pin.rowAndCell().cell;
    const style: vt.Style = if (cell.style_id == 0) .{} else page.styles.get(page.memory, cell.style_id).*;
    const palette = &s.term.colors.palette.current;
    const foreground = rgb24(switch (style.fg_color) {
        .none => s.term.colors.foreground.get() orelse .{ .r = 255, .g = 255, .b = 255 },
        .palette => |idx| palette[idx],
        .rgb => |rgb| rgb,
    });
    const background = rgb24(style.bg(cell, palette) orelse s.term.colors.background.get() orelse .{ .r = 0, .g = 0, .b = 0 });
    const inverse = style.flags.inverse != s.term.modes.get(.reverse_colors);
    fg.* = if (inverse) background else foreground;
    bg.* = if (inverse) foreground else background;
    return if (cell.wide == .wide) 2 else 1;
}

export fn vt_mouse_sgr(s: *Session) bool {
    return s.term.flags.mouse_event != .none and s.term.flags.mouse_format == .sgr;
}
