const std = @import("std");
const vt = @import("ghostty-vt");
pub const panic = std.debug.FullPanic(leopardPanic);

fn leopardPanic(msg: []const u8, _: ?usize) noreturn {
    _ = write(2, msg.ptr, msg.len);
    @trap();
}
pub const std_options: std.Options = .{ .logFn = leopardLog, .page_size_min = 4096, .page_size_max = 4096 };
extern "c" fn write(fd: c_int, bytes: [*]const u8, len: usize) isize;

fn leopardLog(comptime level: std.log.Level, comptime scope: @EnumLiteral(), comptime format: []const u8, args: anytype) void {
    var buf: [2048]u8 = undefined;
    const line = std.fmt.bufPrint(&buf, @tagName(level) ++ "(" ++ @tagName(scope) ++ "): " ++ format ++ "\n", args) catch return;
    _ = write(2, line.ptr, line.len);
}

// Cocoa owns the PTY. The text renderer only needs entropy from the host.
extern "c" fn arc4random() u32;
fn fillRandom(_: ?*anyopaque, bytes: []u8) void {
    var offset: usize = 0;
    while (offset < bytes.len) {
        const word = arc4random();
        const n = @min(bytes.len - offset, @sizeOf(u32));
        @memcpy(bytes[offset..][0..n], std.mem.asBytes(&word)[0..n]);
        offset += n;
    }
}
fn randomSecure(ctx: ?*anyopaque, bytes: []u8) std.Io.RandomSecureError!void {
    fillRandom(ctx, bytes);
}
const leopard_vtable = blk: {
    var table = std.Io.failing.vtable.*;
    table.random = fillRandom;
    table.randomSecure = randomSecure;
    break :blk table;
};
const leopard_io: std.Io = .{ .userdata = null, .vtable = &leopard_vtable };

const Stream = @TypeOf(vt.Terminal.vtStream(@as(*vt.Terminal, undefined)));
const Placement = vt.RenderState.ImagePlacement;
const Session = struct {
    fd: c_int,
    render: vt.RenderState,
    placements: std.ArrayList(Placement),
    term: vt.Terminal,
    stream: Stream,
    text: []const u8 = "",
};
const alloc = std.heap.c_allocator;
export fn vt_open(cols: u16, rows: u16) ?*Session {
    vt.sys.decode_png = vt.sys.decodePngDefault;
    const session = alloc.create(Session) catch return null;
    session.term = vt.Terminal.init(leopard_io, alloc, .{ .cols = cols, .rows = rows }) catch {
        alloc.destroy(session);
        return null;
    };
    session.stream = session.term.vtStream();
    session.text = "";
    session.fd = -1;
    session.render = .empty;
    session.placements = .empty;
    session.stream.handler.effects.write_pty = reply;
    return session;
}
export fn vt_close(s: *Session) void {
    alloc.free(s.text);
    s.render.deinit(alloc);
    s.placements.deinit(alloc);
    s.stream.deinit();
    s.term.deinit(alloc);
    alloc.destroy(s);
}
export fn vt_feed(s: *Session, data: [*]const u8, len: usize) bool {
    s.stream.nextSlice(data[0..len]);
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
    const cell = pin.rowAndCell().cell;
    const style = pin.style(cell);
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

fn reply(handler: *@FieldType(Stream, "handler"), data: []const u8) void {
    const s: *Session = @fieldParentPtr("term", handler.terminal);
    if (s.fd < 0) return;
    var sent: usize = 0;
    while (sent < data.len) {
        const n = write(s.fd, data[sent..].ptr, data.len - sent);
        if (n <= 0) break;
        sent += @intCast(n);
    }
}
export fn vt_attach(s: *Session, fd: c_int, width: u16, height: u16) void {
    s.fd = fd;
    s.term.width_px = width;
    s.term.height_px = height;
}
fn layerOrder(_: void, a: Placement, b: Placement) bool {
    if (a.z != b.z) return a.z < b.z;
    if (a.image_id != b.image_id) return a.image_id < b.image_id;
    return a.protocol.kitty.placement_id < b.protocol.kitty.placement_id;
}
export fn vt_images_update(s: *Session, now_ms: u64, delay: *u32) usize {
    const storage = &s.term.screens.active.kitty_images;
    delay.* = if (storage.animationTick(leopard_io, now_ms)) |ms| @intCast(std.math.clamp(ms, 1, 0xffffffff)) else 0;
    s.placements.clearRetainingCapacity();
    if (storage.placements.count() == 0) return 0;
    s.render.update(alloc, &s.term) catch return 0;
    var it = s.render.imagePlacementIterator();
    while (it.next()) |p| s.placements.append(alloc, p) catch return 0;
    std.mem.sort(Placement, s.placements.items, {}, layerOrder);
    return s.placements.items.len;
}
const DrawImage = extern struct {
    pixels: [*]const u8,
    len: usize,
    iw: u32,
    ih: u32,
    channels: u32,
    x: i32,
    y: i32,
    z: i32,
    ox: u32,
    oy: u32,
    w: u32,
    h: u32,
    sx: u32,
    sy: u32,
    sw: u32,
    sh: u32,
};
export fn vt_get_image(s: *Session, i: usize, out: *DrawImage) bool {
    if (i >= s.placements.items.len) return false;
    const p = s.placements.items[i];
    const img = s.term.screens.active.kitty_images.imageById(p.image_id) orelse return false;
    const bytes = img.renderData().bytes() orelse return false;
    out.* = .{ .pixels = bytes.ptr, .len = bytes.len, .iw = img.width, .ih = img.height, .channels = switch (img.format) {
        .rgb => 3,
        .rgba => 4,
        .gray => 1,
        .gray_alpha => 2,
        else => return false,
    }, .x = p.x, .y = p.y, .z = p.z, .ox = p.offset_x, .oy = p.offset_y, .w = p.width, .h = p.height, .sx = p.source_x, .sy = p.source_y, .sw = p.source_width, .sh = p.source_height };
    return true;
}
