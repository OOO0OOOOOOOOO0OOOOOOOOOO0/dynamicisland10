// =============================================================================
//  Gestes modernes 2 — recent-iOS top gestures on iOS 10 (SpringBoard).
//
//  Top edge, right corner -> a new recent-iOS style Control Center that follows
//                            the finger (MGControlCenter.m).
//  Top edge, left corner  -> the real lock screen (clock, notifications), as on
//                            recent iOS. Unlock as usual (Touch ID / passcode).
//  Top edge, middle       -> the usual Notification Center.
//
//  The top-edge swipe is SpringBoard's Notification Center gesture
//  (SBNotificationCenterController -_handleShowNotificationCenterGesture:).
//  Logs: "[Gestes]" in syslog.
// =============================================================================

#import "MG.h"
#import <objc/runtime.h>
#include <dlfcn.h>
#include <notify.h>

@interface SpringBoard : UIApplication
- (long long)_frontMostAppOrientation;
@end
@interface SBLockScreenManager : NSObject
+ (instancetype)sharedInstance;
@property (readonly) BOOL isUILocked;
- (void)lockUIFromSource:(int)source withOptions:(id)options;
@end

static const CGFloat kRightZone = 0.62;    // swipes starting right of 62% of the width
static const CGFloat kLeftZone  = 0.38;    // swipes starting left of 38% of the width

static BOOL MGLocked(void) {
    SBLockScreenManager *m = [NSClassFromString(@"SBLockScreenManager") sharedInstance];
    return [m respondsToSelector:@selector(isUILocked)] && m.isUILocked;
}
static void MGShowLockScreen(void) {
    SBLockScreenManager *m = [NSClassFromString(@"SBLockScreenManager") sharedInstance];
    if (![m respondsToSelector:@selector(lockUIFromSource:withOptions:)]) { MGLog(@"lockUIFromSource missing"); return; }
    @try { [m lockUIFromSource:1 withOptions:nil]; MGLog(@"top-left swipe -> lock screen, locked=%d", MGLocked()); }
    @catch (NSException *e) { MGLog(@"lock error: %@", e.reason); }
}

// =============================================================================
#pragma mark - Top-right swipe -> Control Center

typedef NS_ENUM(NSInteger, MGRoute) { MGRouteNative, MGRouteCC, MGRouteLock };
static MGRoute sRoute;
static BOOL sLockFired;

%hook SBNotificationCenterController
- (void)_handleShowNotificationCenterGesture:(UIPanGestureRecognizer *)g {
    if (g.state == UIGestureRecognizerStateBegan) {
        sRoute = MGRouteNative;
        sLockFired = NO;
        @try {
            CGPoint p = [g locationInView:nil], t = [g translationInView:nil];
            CGFloat w = [UIScreen mainScreen].bounds.size.width, x = p.x - t.x;
            SpringBoard *sb = (SpringBoard *)[UIApplication sharedApplication];
            long long o = [sb respondsToSelector:@selector(_frontMostAppOrientation)] ? [sb _frontMostAppOrientation] : 1;
            if (o <= 1 && !MGLocked()) {
                if (x >= w * kRightZone) sRoute = MGRouteCC;
                else if (x <= w * kLeftZone) sRoute = MGRouteLock;
            }
            MGLog(@"top swipe from x=%.0f/%.0f -> route %ld", x, w, (long)sRoute);
        } @catch (NSException *e) { sRoute = MGRouteNative; }
    }
    if (sRoute == MGRouteCC && [g isKindOfClass:[UIPanGestureRecognizer class]]) {
        @try { [[MGControlCenter shared] handlePresentationPan:g]; }
        @catch (NSException *e) { MGLog(@"CC error: %@", e.reason); }
        return;
    }
    if (sRoute == MGRouteLock) {
        // pull down a little -> the real lock screen comes down
        if (!sLockFired && (g.state == UIGestureRecognizerStateChanged || g.state == UIGestureRecognizerStateEnded)) {
            CGPoint t = [g translationInView:nil];
            if (t.y > 40 || (g.state == UIGestureRecognizerStateEnded && [g velocityInView:nil].y > 300)) {
                sLockFired = YES;
                MGShowLockScreen();
            }
        }
        return;
    }
    %orig;
}
%end

// Home button closes the Control Center first.
%hook SBHomeHardwareButtonActions
- (void)performSinglePressUpActions {
    if ([MGControlCenter shared].visible) { [[MGControlCenter shared] dismissAnimated:YES]; return; }
    %orig;
}
%end

%ctor {
    MGLog(@"loaded into %@", [[NSBundle mainBundle] bundleIdentifier]);
    %init;
    int token;
    notify_register_dispatch("com.apple.springboard.lockcomplete", &token, dispatch_get_main_queue(), ^(int t) {
        [[MGControlCenter shared] dismissAnimated:NO];
    });
    dispatch_async(dispatch_get_main_queue(), ^{ MGBackendsInit(); });
}
