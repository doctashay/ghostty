const std = @import("std");
const Allocator = std.mem.Allocator;
const Error = error{ OutOfMemory, WuffsError, Overflow };
const Image = struct { width: u32, height: u32, data: []u8 };
extern "c" fn leopard_decode_png([*]const u8, usize, u32, u32, [*]u8) bool;

pub const png = struct {
    pub fn decode(alloc: Allocator, data: []const u8) Error!Image {
        if (data.len < 33 or !std.mem.eql(u8, data[0..8], "\x89PNG\r\n\x1a\n") or
            !std.mem.eql(u8, data[12..16], "IHDR")) return error.WuffsError;
        const w = std.mem.readInt(u32, data[16..20], .big);
        const h = std.mem.readInt(u32, data[20..24], .big);
        if (w == 0 or h == 0 or w > 10000 or h > 10000) return error.Overflow;
        const pixels = try alloc.alloc(u8, w * h * 4);
        errdefer alloc.free(pixels);
        if (!leopard_decode_png(data.ptr, data.len, w, h, pixels.ptr)) return error.WuffsError;
        return .{ .width = w, .height = h, .data = pixels };
    }
};
pub const zlib = struct {
    pub fn decode(alloc: Allocator, data: []const u8, limit: usize, _: ?usize) Error![]u8 {
        var input: std.Io.Reader = .fixed(data);
        const window = try alloc.alloc(u8, std.compress.flate.max_window_len);
        defer alloc.free(window);
        var stream = std.compress.flate.Decompress.init(&input, .zlib, window);
        const output = stream.reader.allocRemaining(alloc, .limited(limit)) catch |err| switch (err) {
            error.OutOfMemory => return error.OutOfMemory,
            error.StreamTooLong => return error.Overflow,
            error.ReadFailed => return error.WuffsError,
        };
        if (input.bufferedLen() != 0) {
            alloc.free(output);
            return error.WuffsError;
        }
        return output;
    }
};
pub const swizzle = struct {
    fn expand(alloc: Allocator, src: []const u8, comptime channels: usize) Error![]u8 {
        const n = src.len / channels;
        const dst = try alloc.alloc(u8, std.math.mul(usize, n, 4) catch return error.OutOfMemory);
        for (0..n) |i| {
            const p = src[i * channels ..];
            dst[4 * i ..][0..4].* = .{ p[0], if (channels == 3) p[1] else p[0], if (channels == 3) p[2] else p[0], if (channels == 2) p[1] else 255 };
        }
        return dst;
    }
    pub fn rgbToRgba(a: Allocator, p: []const u8) Error![]u8 {
        return expand(a, p, 3);
    }
    pub fn gToRgba(a: Allocator, p: []const u8) Error![]u8 {
        return expand(a, p, 1);
    }
    pub fn gaToRgba(a: Allocator, p: []const u8) Error![]u8 {
        return expand(a, p, 2);
    }
    pub fn rgbaSrcOver(dst: []u8, src: []const u8) void {
        for (0..src.len / 4) |i| {
            const s = src[i * 4 ..][0..4];
            const d = dst[i * 4 ..][0..4];
            if (s[3] == 0) continue;
            const sa: u32 = @as(u32, s[3]) * 255;
            const da: u32 = @as(u32, d[3]) * (255 - @as(u32, s[3]));
            const a = sa + da;
            for (0..3) |c| d[c] = @intCast((s[c] * sa + d[c] * da + a / 2) / a);
            d[3] = @intCast((a + 127) / 255);
        }
    }
};
