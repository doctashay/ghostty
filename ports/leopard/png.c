#include <ApplicationServices/ApplicationServices.h>
#include <stdbool.h>
#include <stdint.h>

bool leopard_decode_png(const void *data, size_t length, uint32_t w, uint32_t h, uint8_t *rgba) {
    CGDataProviderRef provider = CGDataProviderCreateWithData(NULL, data, length, NULL);
    if (!provider) return false;
    CGImageRef image = CGImageCreateWithPNGDataProvider(provider, NULL, false, kCGRenderingIntentDefault);
    CGDataProviderRelease(provider);
    if (!image) return false;
    CGContextRef ctx = NULL;
    if (CGImageGetWidth(image) == w && CGImageGetHeight(image) == h) {
        CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
        ctx = CGBitmapContextCreate(rgba, w, h, 8, w * 4, space,
            kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
        CGColorSpaceRelease(space);
    }
    if (ctx) {
        CGContextSetBlendMode(ctx, kCGBlendModeCopy);
        CGContextDrawImage(ctx, CGRectMake(0, 0, w, h), image);
        CGContextRelease(ctx);
        for (size_t i = 0; i < (size_t)w * h * 4; i += 4) {
            unsigned a = rgba[i+3];
            if (a && a < 255) for (size_t c = i; c < i+3; ++c)
                rgba[c] = (rgba[c] * 255u + a / 2) / a;
        }
    }
    CGImageRelease(image);
    return ctx != NULL;
}
