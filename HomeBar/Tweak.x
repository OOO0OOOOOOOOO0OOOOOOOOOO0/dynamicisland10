// =============================================================================
//  Home Bar — iPhone X style home indicator for iOS 10 (SpringBoard).
//
//  A thin white bar sits at the bottom of the screen, everywhere. The bottom
//  screen-edge swipe (Control Center on iOS 10, handled by
//  SBControlCenterController -_handleShowControlCenterGesture:) is taken over:
//
//    swipe up                 -> Home (in an app), unlock (lock screen),
//                                close folder / first page (home screen)
//    swipe up and hold        -> app switcher
//    swipe left / right       -> previous / next app
//
//  In an app, a snapshot of the screen follows the finger as a shrinking card,
//  like on iPhone X. Control Center moves to the top-right corner (package
//  "Gestes modernes", a dependency).
//  Logs: "[HomeBar]" in syslog.
// =============================================================================

#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#include <dlfcn.h>

#define HBLog(fmt, ...) NSLog(@"[HomeBar] " fmt, ##__VA_ARGS__)

@interface SpringBoard : UIApplication
- (id)_accessibilityFrontMostApplication;
- (BOOL)launchApplicationWithIdentifier:(NSString *)identifier suspended:(BOOL)suspended;
- (void)_simulateHomeButtonPress;
- (long long)_frontMostAppOrientation;
- (id)homeHardwareButton;
@end
@interface SBApplication : NSObject
- (NSString *)bundleIdentifier;
@end
@interface SBMainSwitcherViewController : UIViewController
+ (instancetype)sharedInstance;
- (BOOL)isVisible;
- (BOOL)activateSwitcherNoninteractively;
@end
@interface SBAppSwitcherModel : NSObject
+ (instancetype)sharedInstance;
- (NSArray *)mainSwitcherDisplayItems;
@end
@interface SBDisplayItem : NSObject
@property (nonatomic, copy, readonly) NSString *displayIdentifier;
@end
@interface SBLockScreenManager : NSObject
+ (instancetype)sharedInstance;
@property (readonly) BOOL isUILocked;
- (BOOL)unlockUIFromSource:(int)source withOptions:(id)options;
- (void)setPasscodeVisible:(BOOL)visible animated:(BOOL)animated;
- (BOOL)_isPasscodeVisible;
- (id)dashBoardViewController;
- (void)noteMenuButtonSinglePress;
@end
@interface SBDashBoardViewController : UIViewController
- (void)setPasscodeLockVisible:(BOOL)visible animated:(BOOL)animated completion:(id)completion;
- (BOOL)isPasscodeLockVisible;
@end
@interface SBUIController : NSObject
+ (instancetype)sharedInstance;
- (BOOL)handleHomeButtonSinglePressUp;
- (BOOL)handleHomeButtonDoublePressDown;
@end
@interface SBHomeHardwareButtonActions : NSObject
- (void)performSinglePressUpActions;
@end
@interface SBHomeHardwareButton : NSObject
@property (nonatomic, retain) SBHomeHardwareButtonActions *buttonActions;
@end
@interface SBControlCenterController : UIViewController
- (BOOL)isPresented;
@end
@interface NSObject (HBModernCC)
+ (instancetype)shared;
- (BOOL)visible;
- (void)dismissAnimated:(BOOL)animated;
@end
static id HBModernCC(void) {      // the Control Center of "Gestes modernes" 2, if open
    Class c = NSClassFromString(@"MGControlCenter");
    id cc = [c respondsToSelector:@selector(shared)] ? [c shared] : nil;
    return ([cc respondsToSelector:@selector(visible)] && [cc visible]) ? cc : nil;
}
@interface UIWindow (HomeBar)
- (void)_setSecure:(BOOL)secure;
@end

static const CGFloat kBarW = 118.0, kBarH = 5.0, kBarBottom = 8.0;

static SpringBoard *HBApp(void) { return (SpringBoard *)[UIApplication sharedApplication]; }

static NSString *HBFrontAppID(void) {
    SpringBoard *sb = HBApp();
    if (![sb respondsToSelector:@selector(_accessibilityFrontMostApplication)]) return nil;
    SBApplication *app = [sb _accessibilityFrontMostApplication];
    return [app respondsToSelector:@selector(bundleIdentifier)] ? [app bundleIdentifier] : nil;
}
static BOOL HBLocked(void) {
    Class c = NSClassFromString(@"SBLockScreenManager");
    SBLockScreenManager *m = [c respondsToSelector:@selector(sharedInstance)] ? [c sharedInstance] : nil;
    return [m respondsToSelector:@selector(isUILocked)] && m.isUILocked;
}
static SBMainSwitcherViewController *HBSwitcher(void) {
    Class c = NSClassFromString(@"SBMainSwitcherViewController");
    return [c respondsToSelector:@selector(sharedInstance)] ? [c sharedInstance] : nil;
}
static BOOL HBSwitcherVisible(void) {
    SBMainSwitcherViewController *s = HBSwitcher();
    return [s respondsToSelector:@selector(isVisible)] && [s isVisible];
}
static long long HBOrientation(void) {
    SpringBoard *sb = HBApp();
    long long o = [sb respondsToSelector:@selector(_frontMostAppOrientation)] ? [sb _frontMostAppOrientation] : 1;
    return (o >= 1 && o <= 4) ? o : 1;
}
static SBUIController *HBUI(void) {
    Class c = NSClassFromString(@"SBUIController");
    return [c respondsToSelector:@selector(sharedInstance)] ? [c sharedInstance] : nil;
}
static SBLockScreenManager *HBLockManager(void) {
    Class c = NSClassFromString(@"SBLockScreenManager");
    return [c respondsToSelector:@selector(sharedInstance)] ? [c sharedInstance] : nil;
}
// Lock screen: unlock directly when iOS allows it (no passcode), otherwise bring up
// the iOS 10 passcode page (Touch ID works there too: just rest a finger).
static void HBUnlock(void) {
    SBLockScreenManager *m = HBLockManager();
    SBDashBoardViewController *dash = [m respondsToSelector:@selector(dashBoardViewController)] ? [m dashBoardViewController] : nil;
    if ([dash respondsToSelector:@selector(isPasscodeLockVisible)] && [dash isPasscodeLockVisible]) { HBLog(@"passcode already visible"); return; }
    BOOL ok = NO;
    @try { if ([m respondsToSelector:@selector(unlockUIFromSource:withOptions:)]) ok = [m unlockUIFromSource:0 withOptions:nil]; }
    @catch (NSException *e) { ok = NO; }
    HBLog(@"unlockUIFromSource -> %d", ok);
    if (ok || !HBLocked()) return;
    @try {
        if ([dash respondsToSelector:@selector(setPasscodeLockVisible:animated:completion:)]) {
            [dash setPasscodeLockVisible:YES animated:YES completion:nil];
            HBLog(@"dashboard passcode page requested");
            return;
        }
        if ([m respondsToSelector:@selector(noteMenuButtonSinglePress)]) { [m noteMenuButtonSinglePress]; HBLog(@"noteMenuButtonSinglePress"); }
    } @catch (NSException *e) { HBLog(@"passcode error: %@", e.reason); }
}
// Same path as a real press of the home button.
static void HBGoHome(void) {
    if (HBLocked()) { HBUnlock(); return; }
    SBUIController *ui = HBUI();
    BOOL handled = NO;
    @try { if ([ui respondsToSelector:@selector(handleHomeButtonSinglePressUp)]) handled = [ui handleHomeButtonSinglePressUp]; }
    @catch (NSException *e) { handled = NO; }
    HBLog(@"handleHomeButtonSinglePressUp -> %d", handled);
    if (handled) return;
    @try {
        SBHomeHardwareButton *button = [HBApp() respondsToSelector:@selector(homeHardwareButton)] ? [(id)HBApp() homeHardwareButton] : nil;
        SBHomeHardwareButtonActions *actions = [button respondsToSelector:@selector(buttonActions)] ? button.buttonActions : nil;
        if ([actions respondsToSelector:@selector(performSinglePressUpActions)]) { [actions performSinglePressUpActions]; return; }
    } @catch (NSException *e) {}
    SpringBoard *sb = HBApp();
    if ([sb respondsToSelector:@selector(_simulateHomeButtonPress)]) [sb _simulateHomeButtonPress];
}
// The double-press path opened the switcher and then closed it a second later,
// so open it directly.
static BOOL HBOpenSwitcher(void) {
    SBMainSwitcherViewController *s = HBSwitcher();
    BOOL ok = NO;
    @try { if ([s respondsToSelector:@selector(activateSwitcherNoninteractively)]) ok = [s activateSwitcherNoninteractively]; }
    @catch (NSException *e) { ok = NO; }
    HBLog(@"activateSwitcherNoninteractively -> %d", ok);
    if (ok || HBSwitcherVisible()) return YES;
    SBUIController *ui = HBUI();
    @try { if ([ui respondsToSelector:@selector(handleHomeButtonDoublePressDown)]) ok = [ui handleHomeButtonDoublePressDown]; }
    @catch (NSException *e) { ok = NO; }
    HBLog(@"handleHomeButtonDoublePressDown -> %d", ok);
    return ok;
}
static NSArray *HBRecentIDs(void) {
    Class c = NSClassFromString(@"SBAppSwitcherModel");
    SBAppSwitcherModel *m = [c respondsToSelector:@selector(sharedInstance)] ? [c sharedInstance] : nil;
    if (![m respondsToSelector:@selector(mainSwitcherDisplayItems)]) return @[];
    NSMutableArray *ids = [NSMutableArray array];
    for (id item in [m mainSwitcherDisplayItems]) {
        NSString *i = [item respondsToSelector:@selector(displayIdentifier)] ? [item displayIdentifier] : nil;
        if (i.length && ![ids containsObject:i]) [ids addObject:i];
    }
    return ids;
}
static UIImage *HBScreenImage(void) {
    static CFTypeRef (*create)(void);
    static dispatch_once_t once;
    dispatch_once(&once, ^{ create = (CFTypeRef (*)(void))dlsym(RTLD_DEFAULT, "_UICreateScreenUIImage"); });
    if (!create) return nil;
    CFTypeRef img = create();
    return img ? (__bridge_transfer UIImage *)img : nil;
}

// =============================================================================
#pragma mark - Windows

@interface HBPortraitVC : UIViewController
@end
@implementation HBPortraitVC
- (void)loadView {
    UIView *v = [[UIView alloc] initWithFrame:[UIScreen mainScreen].bounds];
    v.backgroundColor = [UIColor clearColor];
    v.userInteractionEnabled = NO;
    self.view = v;
}
- (BOOL)shouldAutorotate { return NO; }
- (UIInterfaceOrientationMask)supportedInterfaceOrientations { return UIInterfaceOrientationMaskPortrait; }
@end

static UIWindow *HBMakeWindow(CGRect frame, CGFloat level) {
    UIWindow *w = [[UIWindow alloc] initWithFrame:frame];
    w.windowLevel = level;
    w.backgroundColor = [UIColor clearColor];
    w.userInteractionEnabled = NO;               // never steals touches
    w.rootViewController = [HBPortraitVC new];
    w.rootViewController.view.frame = (CGRect){CGPointZero, frame.size};
    if ([w respondsToSelector:@selector(_setSecure:)]) [w _setSecure:YES];   // show on the lock screen
    w.hidden = NO;
    return w;
}

// =============================================================================
#pragma mark - Controller

typedef NS_ENUM(NSInteger, HBContext) { HBContextApp, HBContextHome, HBContextLocked, HBContextSwitcher, HBContextControlCenter };

@interface HBController : NSObject
+ (instancetype)shared;
- (void)setup;
- (void)handle:(UIGestureRecognizer *)g;
@end

@implementation HBController {
    UIWindow *_barWindow, *_cardWindow;
    UIView *_bar;
    UIImageView *_backdrop, *_card;
    UIVisualEffectView *_blur;
    UIView *_cardShadow;
    HBContext _ctx;
    long long _orient;
    BOOL _tracking, _switcherFired, _cardActive;
    NSString *_appAtStart;
    NSMutableArray *_forward;       // apps left by swiping right, for swiping back left
    NSTimer *_orientTimer;
}

+ (instancetype)shared {
    static HBController *c;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ c = [HBController new]; });
    return c;
}

- (void)setup {
    if (_barWindow) return;
    CGSize s = [UIScreen mainScreen].bounds.size;
    CGFloat ww = kBarW + 16, wh = kBarH + 12;
    _barWindow = HBMakeWindow(CGRectMake((s.width - ww) / 2, s.height - kBarBottom - kBarH - 6, ww, wh), 100002);
    _bar = [[UIView alloc] initWithFrame:CGRectMake(8, 6, kBarW, kBarH)];
    _bar.backgroundColor = [UIColor whiteColor];
    _bar.layer.cornerRadius = kBarH / 2;
    _bar.layer.shadowColor = [UIColor blackColor].CGColor;
    _bar.layer.shadowOpacity = 0.45;
    _bar.layer.shadowRadius = 2.5;
    _bar.layer.shadowOffset = CGSizeZero;
    _bar.layer.shadowPath = [UIBezierPath bezierPathWithRoundedRect:_bar.bounds cornerRadius:kBarH / 2].CGPath;
    [_barWindow.rootViewController.view addSubview:_bar];
    _forward = [NSMutableArray array];
    _orientTimer = [NSTimer timerWithTimeInterval:1.0 target:self selector:@selector(_refreshBar) userInfo:nil repeats:YES];
    [[NSRunLoop mainRunLoop] addTimer:_orientTimer forMode:NSRunLoopCommonModes];
    HBLog(@"bar ready");
}

// The bar is drawn in portrait only; hide it while a landscape app is in front.
- (void)_refreshBar {
    if (_tracking) return;
    CGFloat a = HBOrientation() == 1 ? 1 : 0;
    if (_barWindow.alpha != a) [UIView animateWithDuration:0.25 animations:^{ self->_barWindow.alpha = a; }];
}

// ---- card (snapshot of the app following the finger) -------------------------

- (void)_ensureCardWindow {
    if (_cardWindow) return;
    CGRect b = [UIScreen mainScreen].bounds;
    _cardWindow = HBMakeWindow(b, 99990);
    _cardWindow.hidden = YES;
    UIView *root = _cardWindow.rootViewController.view;
    _backdrop = [[UIImageView alloc] initWithFrame:b];
    _backdrop.contentMode = UIViewContentModeScaleAspectFill;
    [root addSubview:_backdrop];
    _blur = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleDark]];
    _blur.frame = b;
    [root addSubview:_blur];
    _cardShadow = [[UIView alloc] initWithFrame:b];
    _cardShadow.layer.shadowColor = [UIColor blackColor].CGColor;
    _cardShadow.layer.shadowOpacity = 0.35;
    _cardShadow.layer.shadowRadius = 18;
    _cardShadow.layer.shadowOffset = CGSizeMake(0, 6);
    [root addSubview:_cardShadow];
    _card = [[UIImageView alloc] initWithFrame:b];
    _card.clipsToBounds = YES;
    [_cardShadow addSubview:_card];
}

- (void)_layoutCardUp:(CGFloat)p side:(CGFloat)tx {
    CGSize S = [UIScreen mainScreen].bounds.size;
    CGFloat up = MAX(0, p);
    CGFloat s = MAX(0.38, 1.0 - up / (S.height * 1.15));
    CGFloat cy = S.height - up - S.height * s / 2;           // card bottom follows the finger
    CGFloat cx = S.width / 2 + tx;
    _cardShadow.bounds = (CGRect){CGPointZero, S};
    _cardShadow.center = CGPointMake(cx, cy);
    _cardShadow.transform = CGAffineTransformMakeScale(s, s);
    CGFloat visibleRadius = MIN(18.0, 2.0 + up * 0.12 + fabs(tx) * 0.08);
    _card.layer.cornerRadius = visibleRadius / s;
    _card.frame = _cardShadow.bounds;
    _cardShadow.layer.shadowPath = [UIBezierPath bezierPathWithRoundedRect:_card.frame cornerRadius:_card.layer.cornerRadius].CGPath;
    CGFloat prog = MIN(1.0, MAX(up, fabs(tx)) / 160.0);
    _blur.alpha = prog;
}

- (void)_startCard {
    UIImage *shot = HBScreenImage();
    if (!shot) { HBLog(@"no screen snapshot, card disabled"); return; }
    [self _ensureCardWindow];
    _backdrop.image = shot;
    _card.image = shot;
    _card.alpha = 1;
    _cardShadow.transform = CGAffineTransformIdentity;
    [self _layoutCardUp:0 side:0];
    _cardWindow.alpha = 1;
    _cardWindow.hidden = NO;
    _cardActive = YES;
}

- (void)_finishCardWithAnimations:(void (^)(void))anim duration:(NSTimeInterval)d delayFade:(NSTimeInterval)fade {
    if (!_cardActive) return;
    _cardActive = NO;
    UIWindow *w = _cardWindow;
    [UIView animateWithDuration:d delay:0 usingSpringWithDamping:0.9 initialSpringVelocity:0
                        options:UIViewAnimationOptionBeginFromCurrentState animations:anim completion:nil];
    [UIView animateWithDuration:0.28 delay:fade options:0 animations:^{ w.alpha = 0; }
                     completion:^(BOOL f) { if (!self->_cardActive) w.hidden = YES; }];
}

// ---- bar feedback ----------------------------------------------------------------

- (void)_moveBarUp:(CGFloat)p side:(CGFloat)tx {
    CGFloat dy = -MIN(MAX(p, 0), 60) * 0.12;
    CGFloat dx = MAX(-30, MIN(30, tx * 0.25));
    _bar.transform = CGAffineTransformMakeTranslation(dx, dy);
}
- (void)_resetBar {
    [UIView animateWithDuration:0.45 delay:0 usingSpringWithDamping:0.6 initialSpringVelocity:0
                        options:UIViewAnimationOptionBeginFromCurrentState
                     animations:^{ self->_bar.transform = CGAffineTransformIdentity; } completion:nil];
}

// ---- gesture -----------------------------------------------------------------------

// translation / velocity in the front app's interface coordinates (y < 0 = up)
- (CGPoint)_interfaceVector:(CGPoint)v {
    switch (_orient) {
        case 3: return CGPointMake(v.y, -v.x);    // landscape, home button on the right
        case 4: return CGPointMake(-v.y, v.x);    // landscape, home button on the left
        case 2: return CGPointMake(-v.x, -v.y);
        default: return v;
    }
}

- (void)handle:(UIGestureRecognizer *)gr {
    if (![gr isKindOfClass:[UIPanGestureRecognizer class]]) return;
    UIPanGestureRecognizer *g = (UIPanGestureRecognizer *)gr;
    switch (g.state) {
        case UIGestureRecognizerStateBegan: [self _began:g]; break;
        case UIGestureRecognizerStateChanged: [self _changed:g]; break;
        case UIGestureRecognizerStateEnded: [self _ended:g cancelled:NO]; break;
        case UIGestureRecognizerStateCancelled:
        case UIGestureRecognizerStateFailed: [self _ended:g cancelled:YES]; break;
        default: break;
    }
}

- (void)_began:(UIPanGestureRecognizer *)g {
    [self setup];
    _tracking = YES;
    _switcherFired = NO;
    _orient = HBOrientation();
    _appAtStart = HBFrontAppID();
    if (HBModernCC()) _ctx = HBContextControlCenter;
    else if (HBLocked()) _ctx = HBContextLocked;
    else if (HBSwitcherVisible()) _ctx = HBContextSwitcher;
    else if (_appAtStart) _ctx = HBContextApp;
    else _ctx = HBContextHome;
    if (_ctx == HBContextApp && _orient == 1) {
        @try { [self _startCard]; } @catch (NSException *e) { _cardActive = NO; }
    }
    HBLog(@"swipe began, context %ld, app %@", (long)_ctx, _appAtStart);
}

- (void)_changed:(UIPanGestureRecognizer *)g {
    if (_switcherFired) return;
    CGPoint t = [self _interfaceVector:[g translationInView:nil]];
    CGPoint v = [self _interfaceVector:[g velocityInView:nil]];
    CGFloat p = -t.y;
    [self _moveBarUp:p side:t.x];
    if (_cardActive) [self _layoutCardUp:p side:t.x];
    // pause after going up -> app switcher (not on the lock screen / in the switcher)
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(_holdCheck) object:nil];
    if ((_ctx == HBContextApp || _ctx == HBContextHome) && p > 70 && hypot(v.x, v.y) < 220)
        [self performSelector:@selector(_holdCheck) withObject:nil afterDelay:0.14];
}

- (void)_holdCheck {
    if (!_tracking || _switcherFired) return;
    _switcherFired = YES;
    [_forward removeAllObjects];
    // The switcher opens when the finger lifts: opened while the finger is still down,
    // lifting it closed the switcher again (seen in the device log).
    HBLog(@"hold -> app switcher on release");
    CGSize S = [UIScreen mainScreen].bounds.size;
    [self _finishCardWithAnimations:^{
        self->_cardShadow.transform = CGAffineTransformMakeScale(0.6, 0.6);
        self->_cardShadow.center = CGPointMake(S.width / 2, S.height / 2);
    } duration:0.35 delayFade:0.12];
    [self _resetBar];
}

- (void)_ended:(UIPanGestureRecognizer *)g cancelled:(BOOL)cancelled {
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(_holdCheck) object:nil];
    _tracking = NO;
    [self _resetBar];
    if (_switcherFired) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.05 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            if (!HBOpenSwitcher()) HBGoHome();
        });
        return;
    }
    CGPoint t = [self _interfaceVector:[g translationInView:nil]];
    CGPoint v = [self _interfaceVector:[g velocityInView:nil]];
    CGFloat p = -t.y;
    CGSize S = [UIScreen mainScreen].bounds.size;

    BOOL horizontal = !cancelled && fabs(t.x) > 60 && fabs(t.x) > p * 1.2 &&
                      (_ctx == HBContextApp || _ctx == HBContextHome);
    BOOL home = !cancelled && !horizontal && ((p > 70) || (p > 25 && v.y < -350));

    if (horizontal) {
        NSString *target = nil;
        if (t.x > 0) {                                   // swipe right: previous app
            for (NSString *i in HBRecentIDs()) if (![i isEqualToString:_appAtStart]) { target = i; break; }
            if (target && _appAtStart) [_forward addObject:_appAtStart];
        } else if (_forward.count) {                     // swipe left: back to the app we came from
            target = _forward.lastObject;
            [_forward removeLastObject];
        }
        if (target) {
            HBLog(@"switch app -> %@", target);
            [HBApp() launchApplicationWithIdentifier:target suspended:NO];
            CGFloat dir = t.x > 0 ? 1 : -1;
            [self _finishCardWithAnimations:^{
                self->_cardShadow.center = CGPointMake(S.width / 2 + dir * S.width * 1.1, self->_cardShadow.center.y);
            } duration:0.35 delayFade:0.25];
            return;
        }
    }
    if (home && _ctx == HBContextControlCenter) {
        HBLog(@"swipe up -> close Control Center");
        [HBModernCC() dismissAnimated:YES];
        return;
    }
    if (home) {
        HBLog(@"swipe up -> home (context %ld)", (long)_ctx);
        [_forward removeAllObjects];
        HBGoHome();
        [self _finishCardWithAnimations:^{
            self->_cardShadow.transform = CGAffineTransformMakeScale(0.16, 0.16);
            self->_cardShadow.center = CGPointMake(S.width / 2, S.height * 0.42);
            self->_card.alpha = 0.0;
        } duration:0.4 delayFade:0.12];
        [UIView animateWithDuration:0.1 delay:0.45 options:0 animations:^{ self->_card.alpha = 1; } completion:nil];
        return;
    }
    // not far enough: the card springs back, then the overlay disappears
    if (_cardActive) {
        _cardActive = NO;
        UIWindow *w = _cardWindow;
        [UIView animateWithDuration:0.35 delay:0 usingSpringWithDamping:0.85 initialSpringVelocity:0
                            options:UIViewAnimationOptionBeginFromCurrentState
                         animations:^{ [self _layoutCardUp:0 side:0]; }
                         completion:^(BOOL f) { if (!self->_cardActive) w.hidden = YES; }];
    }
}
@end

// =============================================================================
#pragma mark - Hooks

// Diagnostics: log who closes the app switcher (it closed by itself in 1.0.2).
%hook SBMainSwitcherViewController
- (BOOL)_dismissSwitcherNoninteractivelyWithSource:(long long)source {
    NSArray *st = [NSThread callStackSymbols];
    HBLog(@"switcher dismiss source %lld: %@", source, [[st subarrayWithRange:NSMakeRange(1, MIN((NSUInteger)8, st.count - 1))] componentsJoinedByString:@" | "]);
    return %orig;
}
%end

static BOOL HBIsCCGesture(SBControlCenterController *cc, id gr) {
    @try { return gr && gr == [cc valueForKey:@"_controlCenterGestureRecognizer"]; }
    @catch (NSException *e) { return NO; }
}

%hook SBControlCenterController
// the bottom-edge swipe now drives the home bar instead of Control Center
- (void)_handleShowControlCenterGesture:(UIGestureRecognizer *)gr {
    @try { [[HBController shared] handle:gr]; }
    @catch (NSException *e) { HBLog(@"gesture error: %@", e.reason); }
}
- (void)_beginSystemGesturePresentationWithGestureRecognizer:(id)gr {
    if (!HBIsCCGesture(self, gr)) %orig;
}
// work in apps and on the lock screen even if Control Center is disabled there
- (BOOL)gestureRecognizerShouldBegin:(UIGestureRecognizer *)gr {
    BOOL orig = %orig;
    if (orig || !HBIsCCGesture(self, gr)) return orig;
    BOOL presented = [self respondsToSelector:@selector(isPresented)] && [self isPresented];
    return !presented;
}
%end

%hook SpringBoard
- (void)applicationDidFinishLaunching:(id)app {
    %orig;
    dispatch_async(dispatch_get_main_queue(), ^{ [[HBController shared] setup]; });
}
%end

%ctor {
    HBLog(@"loaded into %@", [[NSBundle mainBundle] bundleIdentifier]);
    %init;
}
