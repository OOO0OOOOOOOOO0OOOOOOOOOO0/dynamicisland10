// =============================================================================
//  Volume Pill — iOS 17 style volume indicator for iOS 10 (SpringBoard).
//
//  The stock square volume HUD (SBVolumeHUDView) is replaced by a slim glass
//  pill that slides in next to the volume buttons (left edge). Touch it to
//  widen it, drag up/down to set the volume. The ringer (silent switch) HUD is
//  left untouched. Icons are original vector drawings.
//  Logs: "[VolPill]" in syslog.
// =============================================================================

#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>

#define VPLog(fmt, ...) NSLog(@"[VolPill] " fmt, ##__VA_ARGS__)

@interface AVSystemController : NSObject
+ (id)sharedAVSystemController;
- (BOOL)getActiveCategoryVolume:(float *)volume andName:(NSString **)name;
- (BOOL)setActiveCategoryVolumeTo:(float)volume;
@end
@interface UIWindow (VolumePill)
- (void)_setSecure:(BOOL)secure;
@end

// geometry: iPhone 5s volume buttons sit on the upper left edge
static const CGFloat kX      = 6.0;
static const CGFloat kY      = 96.0;
static const CGFloat kWCol   = 10.0;
static const CGFloat kHCol   = 138.0;
static const CGFloat kWExp   = 46.0;
static const CGFloat kHExp   = 156.0;

static AVSystemController *VPAudio(void) {
    Class c = NSClassFromString(@"AVSystemController");
    return [c respondsToSelector:@selector(sharedAVSystemController)] ? [c sharedAVSystemController] : nil;
}

// =============================================================================
#pragma mark - Icon (speaker / bell), original drawings

@interface VPIconView : UIView
@property (nonatomic) float level;
@property (nonatomic) BOOL ringer;
@property (nonatomic, strong) UIColor *tint;
@end

@implementation VPIconView
- (instancetype)initWithFrame:(CGRect)f {
    if ((self = [super initWithFrame:f])) {
        self.opaque = NO;
        self.backgroundColor = [UIColor clearColor];
        self.userInteractionEnabled = NO;
        self.contentMode = UIViewContentModeRedraw;
        _tint = [UIColor whiteColor];
    }
    return self;
}
- (void)setLevel:(float)l { _level = l; [self setNeedsDisplay]; }
- (void)setRinger:(BOOL)r { _ringer = r; [self setNeedsDisplay]; }
- (void)setTint:(UIColor *)t { _tint = t; [self setNeedsDisplay]; }

- (void)drawRect:(CGRect)rect {
    CGFloat s = MIN(self.bounds.size.width, self.bounds.size.height);
    CGFloat ox = (self.bounds.size.width - s) / 2, oy = (self.bounds.size.height - s) / 2;
#define P(x, y) CGPointMake(ox + (x) * s, oy + (y) * s)
    [_tint setFill];
    [_tint setStroke];
    if (_ringer) {
        UIBezierPath *b = [UIBezierPath bezierPath];
        [b moveToPoint:P(0.16, 0.74)];
        [b addLineToPoint:P(0.25, 0.62)];
        [b addLineToPoint:P(0.25, 0.45)];
        [b addCurveToPoint:P(0.75, 0.45) controlPoint1:P(0.25, 0.12) controlPoint2:P(0.75, 0.12)];
        [b addLineToPoint:P(0.75, 0.62)];
        [b addLineToPoint:P(0.84, 0.74)];
        [b closePath];
        [b fill];
        [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(ox + s * 0.4, oy + s * 0.78, s * 0.2, s * 0.14)] fill];
        return;
    }
    // speaker body + cone
    UIBezierPath *sp = [UIBezierPath bezierPath];
    [sp moveToPoint:P(0.06, 0.38)];
    [sp addLineToPoint:P(0.24, 0.38)];
    [sp addLineToPoint:P(0.46, 0.18)];
    [sp addLineToPoint:P(0.46, 0.82)];
    [sp addLineToPoint:P(0.24, 0.62)];
    [sp addLineToPoint:P(0.06, 0.62)];
    [sp closePath];
    sp.lineJoinStyle = kCGLineJoinRound;
    sp.lineWidth = s * 0.05;
    [sp fill];
    [sp stroke];
    if (_level <= 0.001f) {           // muted: small cross
        UIBezierPath *x = [UIBezierPath bezierPath];
        [x moveToPoint:P(0.62, 0.38)]; [x addLineToPoint:P(0.86, 0.62)];
        [x moveToPoint:P(0.86, 0.38)]; [x addLineToPoint:P(0.62, 0.62)];
        x.lineWidth = s * 0.08; x.lineCapStyle = kCGLineCapRound;
        [x stroke];
        return;
    }
    int waves = _level < 0.34f ? 1 : (_level < 0.67f ? 2 : 3);
    for (int i = 0; i < waves; i++) {
        CGFloat r = s * (0.16 + 0.14 * i);
        UIBezierPath *a = [UIBezierPath bezierPathWithArcCenter:P(0.46, 0.5) radius:r
                                                     startAngle:-M_PI / 4 endAngle:M_PI / 4 clockwise:YES];
        a.lineWidth = s * 0.075;
        a.lineCapStyle = kCGLineCapRound;
        [a stroke];
    }
#undef P
}
@end

// =============================================================================
#pragma mark - Pill

@interface VPPill : UIView
@property (nonatomic) float level;
@property (nonatomic) BOOL ringer;
- (void)layoutForSize:(CGSize)sz expanded:(BOOL)expanded;
@end

@implementation VPPill {
    UIVisualEffectView *_blur;
    UIView *_tintView, *_fill;
    VPIconView *_icon, *_iconOnFill;
    UIView *_iconClip;
    BOOL _expanded;
}

- (instancetype)initWithFrame:(CGRect)f {
    if ((self = [super initWithFrame:f])) {
        self.layer.masksToBounds = YES;
        self.layer.cornerRadius = kWCol / 2;
        self.layer.borderWidth = 0.75;
        self.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.28].CGColor;
        UIViewAutoresizing flex = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        _blur = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleDark]];
        _blur.frame = self.bounds; _blur.autoresizingMask = flex;
        [self addSubview:_blur];
        _tintView = [[UIView alloc] initWithFrame:self.bounds];
        _tintView.autoresizingMask = flex;
        _tintView.backgroundColor = [UIColor colorWithWhite:0.0 alpha:0.18];
        [self addSubview:_tintView];
        _fill = [UIView new];
        _fill.backgroundColor = [UIColor whiteColor];
        [self addSubview:_fill];
        _icon = [VPIconView new];                       // white icon over the glass
        [self addSubview:_icon];
        _iconClip = [UIView new];                       // dark icon, only where the fill is
        _iconClip.clipsToBounds = YES;
        _iconClip.userInteractionEnabled = NO;
        _iconOnFill = [VPIconView new];
        _iconOnFill.tint = [UIColor colorWithWhite:0.22 alpha:1];
        [_iconClip addSubview:_iconOnFill];
        [self addSubview:_iconClip];
        for (UIView *v in @[_blur, _tintView, _fill]) v.userInteractionEnabled = NO;
    }
    return self;
}

- (void)setLevel:(float)level {
    _level = MAX(0.0f, MIN(1.0f, level));
    _icon.level = _level; _iconOnFill.level = _level;
    [self layoutForSize:self.bounds.size expanded:_expanded];
}
- (void)setRinger:(BOOL)ringer {
    _ringer = ringer;
    _icon.ringer = ringer; _iconOnFill.ringer = ringer;
}

- (void)layoutForSize:(CGSize)sz expanded:(BOOL)expanded {
    _expanded = expanded;
    CGFloat fh = round(sz.height * _level);
    _fill.frame = CGRectMake(0, sz.height - fh, sz.width, fh);
    CGFloat is = 22;
    CGRect ir = CGRectMake((sz.width - is) / 2, sz.height - is - 12, is, is);
    _icon.frame = ir;
    _icon.alpha = expanded ? 1 : 0;
    // the dark copy of the icon is clipped to the white fill
    _iconClip.frame = _fill.frame;
    _iconOnFill.frame = [self convertRect:ir toView:_iconClip];
    _iconClip.alpha = expanded ? 1 : 0;
}
@end

// =============================================================================
#pragma mark - Controller

@interface VPController : NSObject
+ (instancetype)shared;
- (void)showLevel:(float)level ringer:(BOOL)ringer;
@end

@interface VPRootVC : UIViewController
@end
@implementation VPRootVC
- (void)loadView {
    UIView *v = [[UIView alloc] initWithFrame:CGRectMake(0, 0, kWCol, kHCol)];
    v.backgroundColor = [UIColor clearColor];
    self.view = v;
}
- (BOOL)shouldAutorotate { return NO; }
- (UIInterfaceOrientationMask)supportedInterfaceOrientations { return UIInterfaceOrientationMaskPortrait; }
@end

@implementation VPController {
    UIWindow *_window;
    VPPill *_pill;
    NSTimer *_hideTimer;
    BOOL _visible, _expanded, _dragging;
}

+ (instancetype)shared {
    static VPController *c;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ c = [VPController new]; });
    return c;
}

- (void)_ensureWindow {
    if (_window) return;
    _window = [[UIWindow alloc] initWithFrame:[self _frameVisible:NO expanded:NO]];
    _window.windowLevel = (UIWindowLevel)100001;
    _window.backgroundColor = [UIColor clearColor];
    _window.rootViewController = [VPRootVC new];
    if ([_window respondsToSelector:@selector(_setSecure:)]) [_window _setSecure:YES];
    _pill = [[VPPill alloc] initWithFrame:CGRectMake(0, 0, kWCol, kHCol)];
    [_window.rootViewController.view addSubview:_pill];
    UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(_pan:)];
    UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(_tap:)];
    [_pill addGestureRecognizer:pan];
    [_pill addGestureRecognizer:tap];
    _window.hidden = NO;
    _window.alpha = 0;
    VPLog(@"window ready");
}

- (CGRect)_frameVisible:(BOOL)visible expanded:(BOOL)expanded {
    CGFloat w = expanded ? kWExp : kWCol, h = expanded ? kHExp : kHCol;
    CGFloat y = kY - (h - kHCol) / 2;
    CGFloat x = visible ? kX : -w - 4;
    return CGRectMake(x, y, w, h);
}

- (void)_apply:(BOOL)animated {
    CGRect f = [self _frameVisible:_visible expanded:_expanded];
    CGSize sz = f.size;
    CGFloat radius = _expanded ? 18 : sz.width / 2;
    void (^work)(void) = ^{
        self->_window.frame = f;
        self->_window.alpha = self->_visible ? 1 : 0;
        self->_window.rootViewController.view.frame = (CGRect){CGPointZero, sz};
        self->_pill.frame = (CGRect){CGPointZero, sz};
        [self->_pill layoutForSize:sz expanded:self->_expanded];
    };
    CALayer *l = _pill.layer;
    CGFloat from = ((CALayer *)l.presentationLayer ?: l).cornerRadius;
    l.cornerRadius = radius;
    if (animated) {
        CASpringAnimation *a = [CASpringAnimation animationWithKeyPath:@"cornerRadius"];
        a.fromValue = @(from); a.toValue = @(radius);
        a.mass = 1; a.stiffness = 240; a.damping = 26; a.duration = a.settlingDuration;
        [l addAnimation:a forKey:@"cr"];
        [UIView animateWithDuration:0.5 delay:0 usingSpringWithDamping:0.78 initialSpringVelocity:0
                            options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionAllowUserInteraction
                         animations:work completion:nil];
    } else {
        work();
    }
}

- (void)_scheduleHide {
    [_hideTimer invalidate];
    _hideTimer = [NSTimer timerWithTimeInterval:(_expanded ? 2.4 : 1.6) target:self selector:@selector(_hide)
                                       userInfo:nil repeats:NO];
    [[NSRunLoop mainRunLoop] addTimer:_hideTimer forMode:NSRunLoopCommonModes];
}

- (void)_hide {
    if (_dragging) { [self _scheduleHide]; return; }
    _visible = NO;
    _expanded = NO;
    [self _apply:YES];
}

- (void)showLevel:(float)level ringer:(BOOL)ringer {
    [self _ensureWindow];
    _pill.ringer = ringer;
    if (!_dragging) _pill.level = level;
    if (!_visible) {
        _visible = YES;
        [self _apply:YES];
    } else {
        [UIView animateWithDuration:0.18 delay:0 options:UIViewAnimationOptionBeginFromCurrentState
                         animations:^{ [self->_pill layoutForSize:self->_pill.bounds.size expanded:self->_expanded]; }
                         completion:nil];
    }
    [self _scheduleHide];
}

- (void)_setLevelFromPoint:(CGPoint)p {
    CGFloat h = _pill.bounds.size.height;
    float v = (float)MAX(0.0, MIN(1.0, 1.0 - p.y / h));
    _pill.level = v;
    [VPAudio() setActiveCategoryVolumeTo:v];
}

- (void)_tap:(UITapGestureRecognizer *)g {
    _expanded = !_expanded;
    [self _apply:YES];
    [self _scheduleHide];
}

- (void)_pan:(UIPanGestureRecognizer *)g {
    switch (g.state) {
        case UIGestureRecognizerStateBegan:
            _dragging = YES;
            if (!_expanded) { _expanded = YES; [self _apply:YES]; }
            break;
        case UIGestureRecognizerStateChanged:
            [self _setLevelFromPoint:[g locationInView:_pill]];
            break;
        default:
            _dragging = NO;
            [self _scheduleHide];
            break;
    }
}
@end

// =============================================================================
#pragma mark - Hook: replace the stock volume HUD

static BOOL VPHandleHUD(UIView *hud) {
    if (![NSStringFromClass([hud class]) isEqualToString:@"SBVolumeHUDView"]) return NO;
    @try {
        float level = -1;
        @try { level = [[hud valueForKey:@"progress"] floatValue]; } @catch (NSException *e) {}
        NSString *cat = nil;
        float v = 0;
        AVSystemController *av = VPAudio();
        if ([av respondsToSelector:@selector(getActiveCategoryVolume:andName:)] &&
            [av getActiveCategoryVolume:&v andName:&cat]) {
            if (level < 0) level = v;
        }
        BOOL ringer = [cat hasPrefix:@"Ringtone"];
        [[VPController shared] showLevel:(level < 0 ? 0 : level) ringer:ringer];
        return YES;
    } @catch (NSException *e) {
        VPLog(@"failed, falling back to stock HUD: %@", e.reason);
        return NO;
    }
}

%hook SBHUDController
- (void)presentHUDView:(UIView *)hud autoDismissWithDelay:(double)delay {
    if (VPHandleHUD(hud)) return;
    %orig;
}
- (void)presentHUDView:(UIView *)hud {
    if (VPHandleHUD(hud)) return;
    %orig;
}
%end

%ctor {
    VPLog(@"loaded into %@", [[NSBundle mainBundle] bundleIdentifier]);
    %init;
}
