#import <Cocoa/Cocoa.h>
#include <util.h>
#include <sys/wait.h>
#include <sys/ioctl.h>
#include <termios.h>
#include <unistd.h>
#include <signal.h>
#include <errno.h>
#include <mach/mach_time.h>
#include <stdbool.h>
#include <string.h>
#include <stdlib.h>


@interface LeopardTitleBar : NSView
@end

@implementation LeopardTitleBar
// AppKit's frame and standard buttons retain all mouse and accessibility handling.
- (NSView *)hitTest:(NSPoint)point { return nil; }
- (void)mouseEntered:(NSEvent *)event { [self setNeedsDisplay:YES]; }
- (void)mouseExited:(NSEvent *)event { [self setNeedsDisplay:YES]; }
- (void)updateTrackingAreas {
    [super updateTrackingAreas];
    for (NSTrackingArea *area in [[[self trackingAreas] copy] autorelease])
        if ([area owner] == self) [self removeTrackingArea:area];
    NSTrackingArea *area = [[NSTrackingArea alloc] initWithRect:NSMakeRect(5,0,58,NSHeight([self bounds]))
        options:NSTrackingMouseEnteredAndExited|NSTrackingActiveAlways owner:self userInfo:nil];
    [self addTrackingArea:area];
    [area release];
}
- (void)drawRect:(NSRect)dirty {
    NSRect bounds = [self bounds];
    CGFloat width = NSWidth(bounds), height = NSHeight(bounds);
    NSRect outline = NSInsetRect(bounds, 0.5, 0.5);
    outline.origin.y -= 10;
    outline.size.height += 10;
    NSBezierPath *shape = [NSBezierPath bezierPathWithRoundedRect:outline xRadius:7 yRadius:7];
    [[NSColor colorWithCalibratedRed:15/255.0 green:15/255.0 blue:17/255.0 alpha:1] setFill];
    [shape fill];
    [[NSColor colorWithCalibratedWhite:0.30 alpha:1] setStroke];
    [shape stroke];

    const unsigned colors[] = {0xff605c, 0xffbd44, 0x00ca4e};
    NSPoint mouse = [self convertPoint:[[self window] mouseLocationOutsideOfEventStream] fromView:nil];
    BOOL hover = NSPointInRect(mouse,NSMakeRect(5,0,58,height));
    for (int i=0; i<3; i++) {
        NSButton *button = [[self window] standardWindowButton:(NSWindowButton)i];
        NSRect box = [self convertRect:[button bounds] fromView:button];
        CGFloat x = NSMidX(box), y = NSMidY(box);
        unsigned rgb = colors[i];
        [[NSColor colorWithCalibratedRed:((rgb >> 16)&255)/255.0 green:((rgb>>8)&255)/255.0
            blue:(rgb&255)/255.0 alpha:1] setFill];
        [[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(x-6,y-6,12,12)] fill];
        if (hover) {
            [[NSColor colorWithCalibratedWhite:0.14 alpha:1] setStroke];
            NSBezierPath *mark = [NSBezierPath bezierPath];
            CGFloat dy = i == 0 ? 2.5 : 0;
            [mark moveToPoint:NSMakePoint(x-2.5,y-dy)];
            [mark lineToPoint:NSMakePoint(x+2.5,y+dy)];
            if (i != 1) {
                [mark moveToPoint:NSMakePoint(x-dy,y+2.5)];
                [mark lineToPoint:NSMakePoint(x+dy,y-2.5)];
            }
            [mark stroke];
        }
    }
    NSDictionary *attrs = [NSDictionary dictionaryWithObjectsAndKeys:[NSFont systemFontOfSize:14],
        NSFontAttributeName,[NSColor colorWithCalibratedWhite:0.86 alpha:1],NSForegroundColorAttributeName,nil];
    NSString *title = [[self window] title];
    NSSize size = [title sizeWithAttributes:attrs];
    CGFloat x = floor((width - size.width - 18)/2);
    NSImage *icon = [NSImage imageNamed:@"GhostMark"];
    [icon drawInRect:NSMakeRect(x,floor((height-16)/2),14,16) fromRect:NSZeroRect
        operation:NSCompositeSourceOver fraction:1];
    [title drawAtPoint:NSMakePoint(x+18,floor((height-size.height)/2)) withAttributes:attrs];
}
@end

static void InstallLeopardTitleBar(NSWindow *window) {
    NSView *content = [window contentView], *frame = [content superview];
    CGFloat y = NSMaxY([content frame]);
    NSRect bar = NSMakeRect(0,y,NSWidth([frame bounds]),NSHeight([frame bounds])-y);
    LeopardTitleBar *view = [[[LeopardTitleBar alloc] initWithFrame:bar] autorelease];
    [view setAutoresizingMask:NSViewWidthSizable|NSViewMinYMargin];
    [frame addSubview:view positioned:NSWindowAbove relativeTo:nil];
    for (int i=0; i<3; i++) {
        NSButton *b = [window standardWindowButton:(NSWindowButton)i];
        NSRect r = [b frame];
        NSPoint center = [[b superview] convertPoint:NSMakePoint(17+i*20,NSMidY([view bounds])) fromView:view];
        [b setFrameOrigin:NSMakePoint(center.x-NSWidth(r)/2,center.y-NSHeight(r)/2)];
    }
}


typedef struct Session Session;
extern Session *vt_open(unsigned short, unsigned short);
extern bool vt_feed(Session *, const void *, size_t);
extern const void *vt_text(Session *, size_t *);
extern bool vt_cursor(Session *, unsigned short *, unsigned short *);
extern unsigned short vt_colors(Session *, unsigned short, unsigned short, unsigned *, unsigned *);
extern bool vt_mouse_sgr(Session *);
extern bool vt_row_wraps(Session *, unsigned short);
extern void vt_close(Session *);
typedef struct {
    const unsigned char *pixels;
    size_t len;
    uint32_t iw, ih, channels;
    int32_t x, y, z;
    uint32_t ox, oy, w, h, sx, sy, sw, sh;
} KittyImage;
extern void vt_attach(Session *, int, uint16_t, uint16_t);
extern size_t vt_images_update(Session *, uint64_t, uint32_t *);
extern bool vt_get_image(Session *, size_t, KittyImage *);

static int selfTest(void) {
    Session *s = vt_open(80, 24);
    if (!s) return 1;
    int fd, status;
    pid_t pid = forkpty(&fd, NULL, NULL, NULL);
    if (pid < 0) return 2;
    if (!pid) {
        execl("/bin/sh", "sh", "-c", "printf 'old\\033[2J\\033[Habc\\rXY\\033[31m!\\033[0m'", NULL);
        _exit(127);
    }
    char buf[128];
    ssize_t n;
    while ((n = read(fd, buf, sizeof buf)) > 0) {
        for (ssize_t i = 0; i < n; ++i)
            if (!vt_feed(s, buf+i, 1)) return 3;
    }
    close(fd);
    if (waitpid(pid, &status, 0) != pid || status != 0) return 4;
    size_t len = 0;
    const char *view = vt_text(s, &len);
    int ok = view && len >= 3 && !memcmp(view, "XY!", 3);
    if (view) fwrite(view, 1, len, stdout);
    puts("");
    vt_attach(s, -1, 640, 456);
    const char image[] = "\033_Ga=T,i=91,f=32,s=1,v=1,o=z;eJx75pj2HwAGKgKN\033\\";
    const char erase[] = "\033_Ga=d,d=A;\033\\";
    uint32_t delay = 0;
    KittyImage im;
    ok = ok && vt_feed(s, image, sizeof image - 1) && vt_images_update(s, 0, &delay) == 1 &&
        vt_get_image(s, 0, &im) && im.len == 4 && !memcmp(im.pixels, "\xe6\x41\x66\xff", 4) &&
        vt_feed(s, erase, sizeof erase - 1) && vt_images_update(s, 1, &delay) == 0;
    vt_close(s);
    return ok ? 0 : 5;
}

static NSColor *screenColor(unsigned rgb) {
    return [NSColor colorWithCalibratedRed:((rgb >> 16) & 255) / 255.0
        green:((rgb >> 8) & 255) / 255.0 blue:(rgb & 255) / 255.0 alpha:1];
}

@interface TerminalView : NSTextView {
    NSFileHandle *master;
    Session *terminal;
    pid_t child;
    BOOL reportingClick;
    BOOL refreshPending;
    size_t imageCount;
    CGFloat cellWidth, cellHeight;
}
- (BOOL)startCommand:(char **)command;
- (void)updateImages;
@end
@implementation TerminalView
- (BOOL)startCommand:(char **)command {
    terminal = vt_open(80, 24);
    if (!terminal) return NO;
    cellWidth = [@"M" sizeWithAttributes:[NSDictionary dictionaryWithObject:[self font] forKey:NSFontAttributeName]].width;
    cellHeight = [[self layoutManager] defaultLineHeightForFont:[self font]];
    struct winsize ws = {24, 80, lround(cellWidth * 80), lround(cellHeight * 24)};
    int fd;
    child = forkpty(&fd, NULL, NULL, &ws);
    if (child < 0) return NO;
    if (!child) {
        const char *shell = getenv("SHELL");
        if (!shell || shell[0] != '/') shell = "/bin/bash";
        setenv("TERM", "vt100", 1);
        setenv("TERM_PROGRAM", "ghostty", 1);
        setenv("TERM_PROGRAM_VERSION", "1.4.0", 1);
        if (command) execvp(command[0], command);
        else execl(shell, shell, "-l", NULL);
        _exit(127);
    }
    vt_attach(terminal, fd, ws.ws_xpixel, ws.ws_ypixel);
    master = [[NSFileHandle alloc] initWithFileDescriptor:fd closeOnDealloc:YES];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(receive:)
        name:NSFileHandleReadCompletionNotification object:master];
    [master readInBackgroundAndNotify];
    return YES;
}
- (void)displayScreen:(NSString *)screen {
    NSTextStorage *storage = [self textStorage];
    [storage beginEditing];
    [self setString:screen];
    NSUInteger length = [screen length];
    unsigned short col = 0, row = 0;
    NSUInteger start = 0;
    unsigned lastFG = 0xffffff, lastBG = 0;
    for (NSUInteger i = 0; i <= length;) {
        unsigned fg = 0xffffff, bg = 0;
        NSUInteger count = 1;
        if (i < length) {
            if ([screen characterAtIndex:i] == '\n') { col = 0; row++; }
            else {
                count = [screen rangeOfComposedCharacterSequenceAtIndex:i].length;
                col += vt_colors(terminal, col, row, &fg, &bg);
            }
        }
        if (i == length || fg != lastFG || bg != lastBG) {
            if (i > start) {
                NSRange span = NSMakeRange(start, i - start);
                [storage addAttribute:NSForegroundColorAttributeName value:screenColor(lastFG) range:span];
                if (lastBG || !imageCount)
                    [storage addAttribute:NSBackgroundColorAttributeName value:screenColor(lastBG) range:span];
                else
                    [storage removeAttribute:NSBackgroundColorAttributeName range:span];
            }
            start = i; lastFG = fg; lastBG = bg;
        }
        i += count;
    }
    [storage endEditing];
}
- (void)receive:(NSNotification *)note {
    NSData *data = [[note userInfo] objectForKey:NSFileHandleNotificationDataItem];
    if (![data length]) { [NSApp terminate:nil]; return; }
    if (vt_feed(terminal, [data bytes], [data length]) && !refreshPending) {
        refreshPending = YES;
        [self performSelector:@selector(refreshScreen) withObject:nil afterDelay:1.0 / 30.0];
    }
    [master readInBackgroundAndNotify];
}
- (void)refreshScreen {
    refreshPending = NO;
    [self updateImages];
    size_t len = 0;
    const void *p = vt_text(terminal, &len);
    if (!p) return;
    NSString *str = [[NSString alloc] initWithBytes:p length:len encoding:NSUTF8StringEncoding];
    if (str) [self displayScreen:str];
    [str release];
}
- (void)updateImages {
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(updateImages) object:nil];
    uint32_t delay = 0;
    static mach_timebase_info_data_t tb;
    if (!tb.denom) mach_timebase_info(&tb);
    uint64_t ticks = mach_absolute_time();
    uint64_t ms = (ticks / tb.denom * tb.numer) / 1000000;
    imageCount = vt_images_update(terminal, ms, &delay);
    if (delay) [self performSelector:@selector(updateImages) withObject:nil afterDelay:MAX(0.01, delay / 1000.0)];
    [self setNeedsDisplay:YES];
}
- (void)drawImagesInLayer:(int)layer {
    CGContextRef ctx = [[NSGraphicsContext currentContext] graphicsPort];
    NSPoint origin = [self textContainerOrigin];
    origin.x += [[self textContainer] lineFragmentPadding];
    for (size_t i = 0; i < imageCount; i++) {
        KittyImage im;
        if (!vt_get_image(terminal, i, &im)) continue;
        int zLayer = im.z < INT32_MIN / 2 ? -2 : im.z < 0 ? -1 : 0;
        if (zLayer != layer) continue;
        CGColorSpaceRef cs = im.channels <= 2 ? CGColorSpaceCreateDeviceGray() : CGColorSpaceCreateDeviceRGB();
        CFDataRef bytes = CFDataCreate(NULL, im.pixels, im.len);
        CGDataProviderRef data = bytes ? CGDataProviderCreateWithCFData(bytes) : NULL;
        if (bytes) CFRelease(bytes);
        if (!data || !cs) {
            if (data) CGDataProviderRelease(data);
            if (cs) CGColorSpaceRelease(cs);
            continue;
        }
        CGImageAlphaInfo alpha = im.channels % 2 ? kCGImageAlphaNone : kCGImageAlphaLast;
        CGImageRef full = CGImageCreate(im.iw, im.ih, 8, im.channels * 8, im.iw * im.channels,
            cs, alpha, data, NULL, false, kCGRenderingIntentDefault);
        if (full) {
            CGImageRef crop = CGImageCreateWithImageInRect(full, CGRectMake(im.sx, im.sy, im.sw, im.sh));
            if (crop) {
                CGContextSaveGState(ctx);
                CGContextTranslateCTM(ctx, origin.x + im.x * cellWidth + im.ox,
                    origin.y + im.y * cellHeight + im.oy + im.h);
                CGContextScaleCTM(ctx, 1, -1);
                CGContextDrawImage(ctx, CGRectMake(0, 0, im.w, im.h), crop);
                CGContextRestoreGState(ctx);
                CGImageRelease(crop);
            }
            CGImageRelease(full);
        }
        CGDataProviderRelease(data);
        CGColorSpaceRelease(cs);
    }
}
- (void)drawRect:(NSRect)rect {
    if (imageCount) {
        [[self backgroundColor] setFill];
        NSRectFill(rect);
        NSLayoutManager *layout = [self layoutManager];
        NSRange glyphs = [[self textStorage] length] ? [layout glyphRangeForTextContainer:[self textContainer]] : NSMakeRange(0, 0);
        NSPoint origin = [self textContainerOrigin];
        [self drawImagesInLayer:-2];
        if (glyphs.length) [layout drawBackgroundForGlyphRange:glyphs atPoint:origin];
        [self drawImagesInLayer:-1];
        if (glyphs.length) [layout drawGlyphsForGlyphRange:glyphs atPoint:origin];
        [self drawImagesInLayer:0];
    } else if (terminal && vt_mouse_sgr(terminal) && ![self selectedRange].length) {
        [[self backgroundColor] setFill];
        NSRectFill(rect);
        NSTextStorage *storage = [self textStorage];
        NSString *screen = [storage string];
        NSPoint pos = [self textContainerOrigin];
        pos.x += [[self textContainer] lineFragmentPadding];
        CGFloat height = [[self layoutManager] defaultLineHeightForFont:[self font]];
        NSUInteger i = 0;
        while (i < [screen length]) {
            NSUInteger end, contents;
            [screen getLineStart:NULL end:&end contentsEnd:&contents forRange:NSMakeRange(i, 0)];
            NSAttributedString *line = [storage attributedSubstringFromRange:NSMakeRange(i, contents - i)];
            [line drawAtPoint:pos];
            pos.y += height;
            i = end;
        }
    } else {
        [super drawRect:rect];
    }
    unsigned short col, row;
    if (!terminal || !vt_cursor(terminal, &col, &row)) return;
    NSPoint origin = [self textContainerOrigin];
    CGFloat width = [@"M" sizeWithAttributes:[NSDictionary dictionaryWithObject:[self font]
        forKey:NSFontAttributeName]].width;
    CGFloat height = [[self layoutManager] defaultLineHeightForFont:[self font]];
    [[self textColor] set];
    NSRectFill(NSMakeRect(origin.x + [[self textContainer] lineFragmentPadding] + col * width,
        origin.y + (row + 1) * height - 2, width, 2));
}
- (void)copyToPasteboard:(NSPasteboard *)board {
    NSRange selection = [self selectedRange];
    if (!selection.length || !terminal) return;
    NSString *screen = [self string];
    NSMutableString *text = [NSMutableString string];
    NSUInteger start = selection.location;
    unsigned short row = 0;
    for (NSUInteger i = 0; i < NSMaxRange(selection); i++) {
        if ([screen characterAtIndex:i] != '\n') continue;
        if (i >= start) {
            [text appendString:[screen substringWithRange:NSMakeRange(start, i - start)]];
            if (!vt_row_wraps(terminal, row)) [text appendString:@"\n"];
            start = i + 1;
        }
        row++;
    }
    [text appendString:[screen substringWithRange:NSMakeRange(start, NSMaxRange(selection) - start)]];
    [board declareTypes:[NSArray arrayWithObject:NSStringPboardType] owner:nil];
    [board setString:text forType:NSStringPboardType];
}
- (void)copy:(id)sender {
    [self copyToPasteboard:[NSPasteboard generalPasteboard]];
}
- (void)sendMouse:(NSEvent *)event button:(int)button release:(BOOL)release {
    NSPoint point = [self convertPoint:[event locationInWindow] fromView:nil];
    NSPoint origin = [self textContainerOrigin];
    CGFloat cw = [@"M" sizeWithAttributes:[NSDictionary dictionaryWithObject:[self font]
        forKey:NSFontAttributeName]].width;
    CGFloat lh = [[self layoutManager] defaultLineHeightForFont:[self font]];
    int x = 1 + (int)floor((point.x - origin.x - [[self textContainer] lineFragmentPadding]) / cw);
    int y = 1 + (int)floor((point.y - origin.y) / lh);
    x = MAX(1, MIN(80, x)); y = MAX(1, MIN(24, y));
    NSString *seq = [NSString stringWithFormat:@"\033[<%d;%d;%d%c", button, x, y, release ? 'm' : 'M'];
    [master writeData:[seq dataUsingEncoding:NSASCIIStringEncoding]];
}
- (void)mouseDown:(NSEvent *)event {
    reportingClick = terminal && vt_mouse_sgr(terminal) && !([event modifierFlags] & NSShiftKeyMask);
    if (!reportingClick) { [super mouseDown:event]; return; }
    [[self window] makeFirstResponder:self];
    [self sendMouse:event button:0 release:NO];
}
- (void)mouseDragged:(NSEvent *)event {
    if (reportingClick) [self sendMouse:event button:32 release:NO];
    else [super mouseDragged:event];
}
- (void)mouseUp:(NSEvent *)event {
    if (reportingClick) [self sendMouse:event button:0 release:YES];
    else [super mouseUp:event];
    reportingClick = NO;
}
- (void)keyDown:(NSEvent *)event {
    NSString *s = [event characters];
    if (![s length]) return;
    switch ([s characterAtIndex:0]) {
        case NSF1FunctionKey: s = @"\033OP"; break;
        case NSF2FunctionKey: s = @"\033OQ"; break;
        case NSF3FunctionKey: s = @"\033OR"; break;
        case NSF8FunctionKey: s = @"\033[19~"; break;
        case NSUpArrowFunctionKey: s = @"\033[A"; break;
        case NSDownArrowFunctionKey: s = @"\033[B"; break;
        case NSRightArrowFunctionKey: s = @"\033[C"; break;
        case NSLeftArrowFunctionKey: s = @"\033[D"; break;
    }
    [master writeData:[s dataUsingEncoding:NSUTF8StringEncoding]];
}
- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    [master release];
    if (child > 0) { kill(child, SIGHUP); waitpid(child, NULL, WNOHANG); }
    if (terminal) vt_close(terminal);
    [super dealloc];
}
@end
@interface TerminalContainer : NSView {
    NSSize logicalSize;
}
@end
@implementation TerminalContainer
- (id)initWithFrame:(NSRect)frame {
    self = [super initWithFrame:frame];
    if (self) logicalSize = frame.size;
    return self;
}
- (void)setFrameSize:(NSSize)size {
    [super setFrameSize:size];
    if (logicalSize.width > 0) [self setBoundsSize:logicalSize];
}
@end
@interface Delegate : NSObject
@end
@implementation Delegate
- (BOOL)applicationShouldTerminateAfterLastWindowClosed:(NSApplication *)app { return YES; }
@end

int main(int argc, char **argv) {
    if (argc == 2 && !strcmp(argv[1], "--self-test")) return selfTest();
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    [NSApplication sharedApplication];
    NSMenu *menu = [[[NSMenu alloc] initWithTitle:@"Main"] autorelease];
    NSMenuItem *appItem = [menu addItemWithTitle:@"Ghostty" action:NULL keyEquivalent:@""];
    NSMenu *appMenu = [[[NSMenu alloc] initWithTitle:@"Ghostty"] autorelease];
    [appMenu addItemWithTitle:@"Quit Ghostty" action:@selector(terminate:) keyEquivalent:@"q"];
    [menu setSubmenu:appMenu forItem:appItem];
    NSMenuItem *edit = [menu addItemWithTitle:@"Edit" action:NULL keyEquivalent:@""];
    NSMenu *actions = [[[NSMenu alloc] initWithTitle:@"Edit"] autorelease];
    [actions addItemWithTitle:@"Copy" action:@selector(copy:) keyEquivalent:@"c"];
    [actions addItemWithTitle:@"Select All" action:@selector(selectAll:) keyEquivalent:@"a"];
    [menu setSubmenu:actions forItem:edit];
    [NSApp setMainMenu:menu];
    Delegate *delegate = [[[Delegate alloc] init] autorelease];
    [NSApp setDelegate:delegate];
    NSFont *font = [NSFont userFixedPitchFontOfSize:14];
    CGFloat cw = [@"M" sizeWithAttributes:[NSDictionary dictionaryWithObject:font forKey:NSFontAttributeName]].width;
    CGFloat lh = [[[[NSLayoutManager alloc] init] autorelease] defaultLineHeightForFont:font];
    NSRect frame = NSMakeRect(0, 0, ceil(80*cw)+16, ceil(24*lh)+12);
    NSWindow *window = [[NSWindow alloc] initWithContentRect:frame styleMask:
        NSTitledWindowMask|NSClosableWindowMask|NSMiniaturizableWindowMask|NSResizableWindowMask backing:NSBackingStoreBuffered defer:NO];
    TerminalView *view = [[[TerminalView alloc] initWithFrame:frame] autorelease];
    [view setEditable:NO];
    [view setSelectable:YES];
    [view setVerticallyResizable:NO];
    [view setFont:font];
    [view setBackgroundColor:[NSColor blackColor]];
    [view setTextColor:[NSColor whiteColor]];
    [view setTextContainerInset:NSMakeSize(2, 4)];
    TerminalContainer *container = [[[TerminalContainer alloc] initWithFrame:frame] autorelease];
    [container addSubview:view];
    [window setContentView:container];
    [window setContentAspectRatio:frame.size];
    [window setContentMinSize:frame.size];
    [window setShowsResizeIndicator:NO];
    [window setTitle:@"Ghostty"];
    InstallLeopardTitleBar(window);
    [window center];
    char **command = argc >= 3 && !strcmp(argv[1], "-e") ? argv + 2 : NULL;
    if (![view startCommand:command]) return 1;
    [window makeFirstResponder:view];
    [window makeKeyAndOrderFront:nil];
    [NSApp run];
    [pool drain];
    return 0;
}
