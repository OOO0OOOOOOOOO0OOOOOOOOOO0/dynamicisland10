// =============================================================================
//  Gestes modernes — recent iOS top-edge gestures on iOS 10 (SpringBoard).
//
//  iOS 10: swipe down from the top edge  -> Notification Center (lock-screen look)
//          swipe up from the bottom edge -> Control Center
//
//  With this tweak (like iOS 11+ on recent iPhones):
//    top-right corner, swipe down -> Control Center
//    top-left / middle, swipe down -> Notification Center, as before
//    bottom edge still opens Control Center.
//
//  How: SpringBoard's top screen-edge pan recognizer (a UIScreenEdgePanGestureRecognizer
//  subclass) is watched. When it begins in the right zone, it is failed (so
//  Notification Center does not open) and Control Center is presented instead.
//  If Control Center can't be presented, nothing is changed.
//  Logs: "[Gestes]" in syslog.
// =============================================================================

#import <UIKit/UIKit.h>
#import <UIKit/UIGestureRecognizerSubclass.h>

#define MGLog(fmt, ...) NSLog(@"[Gestes] " fmt, ##__VA_ARGS__)

@interface SBControlCenterController : NSObject
+ (instancetype)sharedInstance;
- (void)presentAnimated:(BOOL)animated;
- (void)presentAnimated:(BOOL)animated completion:(void (^)(void))completion;
- (BOOL)isPresented;
@end

static const CGFloat kRightZone = 0.62;   // touches starting right of 62% of the width
static const CGFloat kTopBand   = 44.0;   // must start near the top edge

static BOOL MGPresentControlCenter(void) {
    Class c = NSClassFromString(@"SBControlCenterController");
    if (![c respondsToSelector:@selector(sharedInstance)]) return NO;
    SBControlCenterController *cc = [c sharedInstance];
    if (!cc) return NO;
    if ([cc respondsToSelector:@selector(isPresented)] && [cc isPresented]) return YES;
    if ([cc respondsToSelector:@selector(presentAnimated:completion:)]) {
        [cc presentAnimated:YES completion:nil];
        return YES;
    }
    if ([cc respondsToSelector:@selector(presentAnimated:)]) {
        [cc presentAnimated:YES];
        return YES;
    }
    return NO;
}

// Is this SpringBoard's top-edge recognizer, starting in the top-right corner?
static BOOL MGIsTopRightStart(UIScreenEdgePanGestureRecognizer *g) {
    if (![NSStringFromClass([g class]) hasPrefix:@"SB"]) return NO;
    if (!(g.edges & UIRectEdgeTop)) return NO;
    // screen coordinates, portrait (SpringBoard on iPhone 5s does not rotate)
    CGPoint p = [g locationInView:nil];
    CGFloat w = [UIScreen mainScreen].bounds.size.width;
    CGPoint t = [g translationInView:nil];
    CGFloat startY = p.y - t.y, startX = p.x - t.x;
    return startY <= kTopBand && startX >= w * kRightZone;
}

%hook UIScreenEdgePanGestureRecognizer
- (void)setState:(UIGestureRecognizerState)state {
    if (state == UIGestureRecognizerStateBegan) {
        BOOL redirect = NO;
        @try {
            redirect = MGIsTopRightStart((UIScreenEdgePanGestureRecognizer *)self);
        } @catch (NSException *e) {
            redirect = NO;
        }
        if (redirect) {
            MGLog(@"top-right swipe on %@ -> Control Center", NSStringFromClass([self class]));
            BOOL ok = NO;
            @try { ok = MGPresentControlCenter(); } @catch (NSException *e) { ok = NO; }
            if (ok) {
                %orig(UIGestureRecognizerStateFailed);   // Notification Center stays closed
                return;
            }
            MGLog(@"Control Center unavailable, keeping Notification Center");
        }
    }
    %orig;
}
%end

%ctor {
    MGLog(@"loaded into %@", [[NSBundle mainBundle] bundleIdentifier]);
    %init;
}
