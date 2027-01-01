// A second screen with two pixels for each point, for as long as this runs. So pictures are sharp whatever screen is
// attached, and when there is none. It is large enough for a window of 1200 by 768 at twice its size, see sharp-window.m.
// It prints "ready" once windows can go there, and ends with whoever started it.
//   clang -fobjc-arc -framework Cocoa scripts/sharp-screen.m -o sharp-screen && ./sharp-screen
// macOS has no public way to make a screen, so this names the classes itself. Only for our own pictures, never in the app.
#import <Cocoa/Cocoa.h>

@interface CGVirtualDisplayDescriptor : NSObject
@property(retain) dispatch_queue_t queue;
@property(retain) NSString *name;
@property uint32_t maxPixelsWide, maxPixelsHigh, vendorID, productID, serialNum;
@property CGSize sizeInMillimeters;
@property CGPoint redPrimary, greenPrimary, bluePrimary, whitePoint;
@end
@interface CGVirtualDisplayMode : NSObject
- (instancetype)initWithWidth:(uint32_t)width height:(uint32_t)height refreshRate:(double)rate;
@end
@interface CGVirtualDisplaySettings : NSObject
@property(retain) NSArray *modes;
@property uint32_t hiDPI;
@end
@interface CGVirtualDisplay : NSObject
@property(readonly) uint32_t displayID;
- (instancetype)initWithDescriptor:(CGVirtualDisplayDescriptor *)descriptor;
- (BOOL)applySettings:(CGVirtualDisplaySettings *)settings;
@end

static id make(NSString *name) { return [NSClassFromString(name) alloc]; }

int main(void) {
  @autoreleasepool {
    CGVirtualDisplayDescriptor *about = [make(@"CGVirtualDisplayDescriptor") init];
    about.queue = dispatch_get_main_queue();
    about.name = @"Pictures of Nua";
    about.maxPixelsWide = 5120;
    about.maxPixelsHigh = 3200;
    about.sizeInMillimeters = CGSizeMake(600, 375);
    about.vendorID = 0x4e55;
    about.productID = 0x4e41;
    about.serialNum = 2;
    // The colors of sRGB, so pictures have the colors the app writes.
    about.redPrimary = CGPointMake(0.64, 0.33);
    about.greenPrimary = CGPointMake(0.30, 0.60);
    about.bluePrimary = CGPointMake(0.15, 0.06);
    about.whitePoint = CGPointMake(0.3127, 0.3290);
    CGVirtualDisplaySettings *settings = [make(@"CGVirtualDisplaySettings") init];
    settings.hiDPI = 1;
    settings.modes = @[ [make(@"CGVirtualDisplayMode") initWithWidth:2560 height:1600 refreshRate:60] ];
    // Right after another one ended macOS refuses for a moment.
    CGVirtualDisplay *screen = nil;
    for (int tries = 0; tries < 20; tries++) {
      screen = [make(@"CGVirtualDisplay") initWithDescriptor:about];
      if ([screen applySettings:settings]) break;
      screen = nil;
      [NSThread sleepForTimeInterval:0.5];
    }
    if (!screen) {
      fputs("macOS did not make a sharp screen.\n", stderr);
      return 1;
    }
    pid_t parent = getppid();
    __block BOOL isReady = NO;
    [NSTimer scheduledTimerWithTimeInterval:0.2 repeats:YES block:^(NSTimer *timer) {
      if (getppid() != parent) exit(0);
      if (isReady || !CGDisplayIsActive(screen.displayID)) return;
      CGDisplayModeRef mode = CGDisplayCopyDisplayMode(screen.displayID);
      size_t points = CGDisplayModeGetWidth(mode), pixels = CGDisplayModeGetPixelWidth(mode);
      CGDisplayModeRelease(mode);
      if (pixels != points * 2) return;
      isReady = YES;
      puts("ready");
      fflush(stdout);
    }];
    [[NSRunLoop mainRunLoop] run];
  }
}
