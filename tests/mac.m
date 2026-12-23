// Draws an SVG with macOS's own renderer.

#import <AppKit/AppKit.h>

/// Fills `rgba` with the image at `side` pixels, premultiplied, by rows from the top. The bitmap
/// has colours because a grey one came out blank.
bool phozphor_draw_svg(const uint8_t *source, size_t source_size, uint8_t *rgba, size_t side) {
    @autoreleasepool {
        memset(rgba, 0, side * side * 4);
        NSData *data = [NSData dataWithBytes:source length:source_size];
        NSImage *image = [[NSImage alloc] initWithData:data];
        if (image == nil) return false;
        NSBitmapImageRep *bitmap =
            [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:&rgba
                                                    pixelsWide:(NSInteger)side
                                                    pixelsHigh:(NSInteger)side
                                                 bitsPerSample:8
                                               samplesPerPixel:4
                                                      hasAlpha:YES
                                                      isPlanar:NO
                                                colorSpaceName:NSDeviceRGBColorSpace
                                                   bytesPerRow:(NSInteger)side * 4
                                                  bitsPerPixel:32];
        NSGraphicsContext *context =
            [NSGraphicsContext graphicsContextWithBitmapImageRep:bitmap];
        if (context == nil) return false;
        [NSGraphicsContext saveGraphicsState];
        [NSGraphicsContext setCurrentContext:context];
        [image drawInRect:NSMakeRect(0, 0, side, side)];
        [context flushGraphics];
        [NSGraphicsContext restoreGraphicsState];
        return true;
    }
}
