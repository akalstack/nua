// Lets the app draw with four pixels for each point, for pictures that are shown close up on a phone. macOS itself has
// screens with two at most. site-pictures.sh loads it into the app, which is never changed for it:
//   DYLD_INSERT_LIBRARIES=sharp-window.dylib NUA_PHOTOGRAPHER=<sharp-photo> Nua.app/Contents/MacOS/Selancar …
// The window believes that its screen has four. For a picture it is shown at twice its size, on the screen that
// sharp-screen.m makes, so each of the four gets a pixel of its own there. Nothing is enlarged.
// macOS has no public way for either, so this names the calls itself. Only for our own pictures, never in the app.
#import <Cocoa/Cocoa.h>
#import <objc/runtime.h>

extern int CGSMainConnectionID(void);
extern int CGSSetWindowTransform(int connection, int window, CGAffineTransform fromScreenToWindow);

static BOOL isOurs(NSScreen *screen) { return [screen.localizedName isEqual:@"Pictures of Nua"]; }
static CGFloat ofWindow(NSWindow *window, SEL name) { return 4; }
// Never another screen, so no window goes to one that a person looks at.
static CGFloat ofScreen(NSScreen *screen, SEL name) { return isOurs(screen) ? 4 : 1; }

static BOOL (*launch)(NSTask *, SEL, NSError **);
/// "shot:" of a rehearsal asks screencapture with "-l<window> <file>". Ours takes the picture instead.
static BOOL launchOurs(NSTask *task, SEL name, NSError **error) {
  NSArray<NSString *> *words = task.arguments;
  if ([task.executableURL.lastPathComponent isEqual:@"screencapture"] && [words[words.count - 2] hasPrefix:@"-l"]) {
    int number = [words[words.count - 2] substringFromIndex:2].intValue;
    for (NSScreen *screen in NSScreen.screens) {
      if (!isOurs(screen)) continue;
      // Counted from the upper left corner of the first screen.
      CGFloat x = NSMinX(screen.frame) + 40, y = NSMaxY(NSScreen.screens[0].frame) - NSMaxY(screen.frame) + 40;
      CGSSetWindowTransform(CGSMainConnectionID(), number, CGAffineTransformMake(0.5, 0, 0, 0.5, -x / 2, -y / 2));
    }
    task.executableURL = [NSURL fileURLWithPath:@(getenv("NUA_PHOTOGRAPHER"))];
    task.arguments = @[ @(number).stringValue, words.lastObject ];
  }
  return launch(task, name, error);
}

__attribute__((constructor)) static void begin(void) {
  // The helpers of the app get it too.
  if (!getenv("NUA_PHOTOGRAPHER") || ![NSBundle.mainBundle.bundleIdentifier isEqual:@"com.akalstack.selancar"]) return;
  method_setImplementation(class_getInstanceMethod(NSWindow.class, @selector(backingScaleFactor)), (IMP)ofWindow);
  method_setImplementation(class_getInstanceMethod(NSScreen.class, @selector(backingScaleFactor)), (IMP)ofScreen);
  Method start = class_getInstanceMethod([[NSTask new] class], @selector(launchAndReturnError:));
  launch = (void *)method_setImplementation(start, (IMP)launchOurs);
}
