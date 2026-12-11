// =============================================================================
//  Gestes modernes 2 — recent-iOS top gestures on iOS 10 (SpringBoard).
//
//  Top edge, right corner  -> a new recent-iOS style Control Center that follows
//                             the finger (MGControlCenter.m).
//  Top edge, left / middle -> the real Notification Center, restyled as the lock
//                             screen: lock wallpaper, big clock with the date
//                             above it, the notifications underneath.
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
@interface SBWallpaperController : NSObject
+ (instancetype)sharedInstance;
@end
@interface NSObject (MGWallpaper)
- (UIImage *)wallpaperImage;
@end

static const CGFloat kRightZone = 0.62;    // swipes starting right of 62% of the width
static char kWallKey, kClockKey, kInsetKey;

static id MGIvar(id o, NSString *k) {
    @try { return [o valueForKey:k]; } @catch (NSException *e) { return nil; }
}

// =============================================================================
#pragma mark - Top-right swipe -> Control Center

static BOOL sRouteCC;

%hook SBNotificationCenterController
- (void)_handleShowNotificationCenterGesture:(UIPanGestureRecognizer *)g {
    if (g.state == UIGestureRecognizerStateBegan) {
        sRouteCC = NO;
        @try {
            CGPoint p = [g locationInView:nil], t = [g translationInView:nil];
            CGFloat w = [UIScreen mainScreen].bounds.size.width;
            SpringBoard *sb = (SpringBoard *)[UIApplication sharedApplication];
            long long o = [sb respondsToSelector:@selector(_frontMostAppOrientation)] ? [sb _frontMostAppOrientation] : 1;
            sRouteCC = (o <= 1) && (p.x - t.x) >= w * kRightZone;
        } @catch (NSException *e) { sRouteCC = NO; }
        if (sRouteCC) MGLog(@"top-right swipe -> Control Center");
    }
    if (sRouteCC && [g isKindOfClass:[UIPanGestureRecognizer class]]) {
        @try { [[MGControlCenter shared] handlePresentationPan:g]; }
        @catch (NSException *e) { MGLog(@"CC error: %@", e.reason); }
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

// =============================================================================
#pragma mark - Left / middle swipe -> Notification Center as a lock screen

static UIImage *MGLockWallpaper(void) {
    id wc = [NSClassFromString(@"SBWallpaperController") sharedInstance];
    for (NSString *k in @[@"_lockscreenWallpaperView", @"_sharedWallpaperView", @"_homescreenWallpaperView"]) {
        id v = MGIvar(wc, k);
        if ([v respondsToSelector:@selector(wallpaperImage)]) {
            UIImage *img = [v wallpaperImage];
            if (img) return img;
        }
    }
    return nil;
}

static void MGStyleNotificationCenter(UIViewController *vc) {
    @try {
        UIView *bg = MGIvar(vc, @"_backgroundView");
        if (!bg) return;
        UIImageView *wall = objc_getAssociatedObject(bg, &kWallKey);
        if (!wall) {
            wall = [[UIImageView alloc] initWithFrame:bg.bounds];
            wall.contentMode = UIViewContentModeScaleAspectFill;
            wall.clipsToBounds = YES;
            wall.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
            UIView *shade = [[UIView alloc] initWithFrame:wall.bounds];
            shade.backgroundColor = [UIColor colorWithWhite:0 alpha:0.18];
            shade.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
            [wall addSubview:shade];
            objc_setAssociatedObject(bg, &kWallKey, wall, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        if (!wall.image) wall.image = MGLockWallpaper();
        wall.hidden = (wall.image == nil);       // no wallpaper found: keep the stock blur
        wall.frame = bg.bounds;
        if (wall.superview != bg) [bg addSubview:wall]; else [bg bringSubviewToFront:wall];
    } @catch (NSException *e) { MGLog(@"NC style: %@", e.reason); }
}

static void MGRefreshWallpaper(UIViewController *vc) {
    UIView *bg = MGIvar(vc, @"_backgroundView");
    UIImageView *wall = bg ? objc_getAssociatedObject(bg, &kWallKey) : nil;
    wall.image = nil;                            // picked up again (wallpaper may have changed)
    MGStyleNotificationCenter(vc);
}

%group LockNC
%hook SBNotificationCenterViewController
- (void)viewWillAppear:(BOOL)animated {
    %orig;
    MGRefreshWallpaper((UIViewController *)self);
}
- (void)viewDidLayoutSubviews {
    %orig;
    MGStyleNotificationCenter((UIViewController *)self);
}
%end

// the big clock scrolls with the notification list, above the first notification
%hook NCNotificationSectionListViewController
- (void)viewDidLayoutSubviews {
    %orig;
    @try {
        UICollectionView *cv = [(UICollectionViewController *)self collectionView];
        if (![cv isKindOfClass:[UICollectionView class]]) return;
        CGFloat h = [MGClockView preferredHeight];
        UIEdgeInsets in = cv.contentInset;
        NSArray *st = objc_getAssociatedObject(cv, &kInsetKey);   // @[applied, base]
        CGFloat base = in.top;
        if (st.count == 2 && fabs([st[0] doubleValue] - in.top) < 0.5) base = [st[1] doubleValue];
        CGFloat top = base + h;
        if (fabs(top - in.top) >= 0.5) {
            BOOL atTop = cv.contentOffset.y <= -in.top + 1;
            in.top = top;
            objc_setAssociatedObject(cv, &kInsetKey, @[@(top), @(base)], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            cv.contentInset = in;
            if (atTop) cv.contentOffset = CGPointMake(cv.contentOffset.x, -top);
        }
        MGClockView *clock = objc_getAssociatedObject(cv, &kClockKey);
        if (!clock) {
            clock = [[MGClockView alloc] initWithFrame:CGRectZero];
            objc_setAssociatedObject(cv, &kClockKey, clock, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            [cv addSubview:clock];
            MGLog(@"lock screen clock added to Notification Center");
        }
        clock.frame = CGRectMake(0, -h, cv.bounds.size.width, h);
    } @catch (NSException *e) { MGLog(@"NC clock: %@", e.reason); }
}
%end
%end

%ctor {
    MGLog(@"loaded into %@", [[NSBundle mainBundle] bundleIdentifier]);
    dlopen("/System/Library/PrivateFrameworks/UserNotificationsUIKit.framework/UserNotificationsUIKit", RTLD_LAZY);
    %init;
    if (NSClassFromString(@"SBNotificationCenterViewController") && NSClassFromString(@"NCNotificationSectionListViewController"))
        %init(LockNC);
    int token;
    notify_register_dispatch("com.apple.springboard.lockcomplete", &token, dispatch_get_main_queue(), ^(int t) {
        [[MGControlCenter shared] dismissAnimated:NO];
    });
    dispatch_async(dispatch_get_main_queue(), ^{ MGBackendsInit(); });
}
