// =============================================================================
//  Dynamic Island 10 — v2.0
//  A cosmetic Dynamic Island for iOS 10.3.x (iPhone 5s & co), via Cydia Substrate.
//
//  SpringBoard : the island itself (idle pill, live activities, banners, expanded
//                view, tap / long-press, black or glass style).
//  Clock app   : watches the stopwatch readout and publishes its state to
//                SpringBoard through a libnotify notification (64-bit state).
//
//  All icons are drawn in code (original vector paths), no Apple artwork is used.
//  Logs: "[DI10]" in syslog.
// =============================================================================

#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/message.h>
#include <notify.h>
#include <dlfcn.h>

#define DILog(fmt, ...) NSLog(@"[DI10] " fmt, ##__VA_ARGS__)
#define kSWNotify "com.claude.di10.stopwatch"

enum { DISWNone = 0, DISWRunning = 1, DISWPaused = 2 };
// state = (milliseconds << 2) | mode
//   running -> ms = epoch ms at which the stopwatch was at 0 (virtual start)
//   paused  -> ms = elapsed ms
static inline uint64_t DIEncode(int mode, uint64_t ms) { return (ms << 2) | (uint64_t)(mode & 3); }
static inline double DINowEpoch(void) { return [[NSDate date] timeIntervalSince1970]; }

// ---- geometry (iPhone 5s: 320 pt wide; proportions of the real island) ------
static const CGFloat kTop      = 2.0;
static const CGFloat kH        = 30.0;    // compact height
static const CGFloat kIdleW    = 104.0;
static const CGFloat kCompactW = 190.0;
static const CGFloat kGap      = 6.0;     // gap between island and bubble

// ---- system colours (dark appearance values) --------------------------------
#define DIRGB(r, g, b) [UIColor colorWithRed:(r) / 255.0 green:(g) / 255.0 blue:(b) / 255.0 alpha:1.0]
static UIColor *DIOrange(void) { return DIRGB(255, 159, 10); }
static UIColor *DIGreen(void)  { return DIRGB(48, 209, 88); }
static UIColor *DIRed(void)    { return DIRGB(255, 69, 58); }
static UIColor *DIBlue(void)   { return DIRGB(10, 132, 255); }
static UIColor *DIGray(void)   { return DIRGB(152, 152, 157); }

@interface UIApplication (DI10)
- (BOOL)launchApplicationWithIdentifier:(NSString *)identifier suspended:(BOOL)suspended;
@end
@interface UIWindow (DI10)
- (void)_setSecure:(BOOL)secure;
@end

static NSString *DIFormatSW(double secs, BOOL cents) {
    if (secs < 0) secs = 0;
    long t = (long)secs, h = t / 3600, m = (t / 60) % 60, s = t % 60;
    int cs = (int)((secs - floor(secs)) * 100.0);
    NSString *base = (h > 0) ? [NSString stringWithFormat:@"%ld:%02ld:%02ld", h, m, s]
                             : [NSString stringWithFormat:@"%02ld:%02ld", m, s];
    return cents ? [base stringByAppendingFormat:@",%02d", cs] : base;
}

static UIColor *DIArtworkColor(UIImage *img) {
    if (!img.CGImage) return nil;
    unsigned char px[4] = {0, 0, 0, 0};
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    CGContextRef c = CGBitmapContextCreate(px, 1, 1, 8, 4, cs, kCGImageAlphaPremultipliedLast);
    if (c) {
        CGContextSetInterpolationQuality(c, kCGInterpolationMedium);
        CGContextDrawImage(c, CGRectMake(0, 0, 1, 1), img.CGImage);
        CGContextRelease(c);
    }
    CGColorSpaceRelease(cs);
    UIColor *col = [UIColor colorWithRed:px[0] / 255.0 green:px[1] / 255.0 blue:px[2] / 255.0 alpha:1];
    CGFloat hh = 0, ss = 0, bb = 0, aa = 0;
    [col getHue:&hh saturation:&ss brightness:&bb alpha:&aa];
    if (ss < 0.15) return [UIColor colorWithWhite:0.92 alpha:1];
    return [UIColor colorWithHue:hh saturation:MIN(1.0, ss * 1.25) brightness:MAX(0.80, bb) alpha:1];
}

// =============================================================================
#pragma mark - Icons (original vector drawings)

typedef NS_ENUM(NSInteger, DIIcon) {
    DIIconNone = 0, DIIconStopwatch, DIIconBell, DIIconBellSlash, DIIconBattery, DIIconBolt,
    DIIconLock, DIIconPlay, DIIconPause, DIIconNext, DIIconPrev, DIIconNote, DIIconDot,
};

@interface DIIconView : UIView
@property (nonatomic) DIIcon kind;
@property (nonatomic, strong) UIColor *tint;
@property (nonatomic) CGFloat level;      // battery 0..1
- (void)setKind:(DIIcon)kind color:(UIColor *)color;
- (void)setLockOpen:(BOOL)open animated:(BOOL)animated;
@end

@implementation DIIconView {
    CAShapeLayer *_shackle;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.opaque = NO;
        self.backgroundColor = [UIColor clearColor];
        self.contentMode = UIViewContentModeRedraw;
        self.userInteractionEnabled = NO;
        _tint = [UIColor whiteColor];
        _level = 1.0;
        _shackle = [CAShapeLayer layer];
        _shackle.fillColor = nil;
        _shackle.lineCap = kCALineCapRound;
        _shackle.hidden = YES;
        [self.layer addSublayer:_shackle];
    }
    return self;
}

- (void)setKind:(DIIcon)kind color:(UIColor *)color {
    _kind = kind;
    _tint = color ?: [UIColor whiteColor];
    [self _updateShackle];
    [self setNeedsDisplay];
}

- (void)setLevel:(CGFloat)level { _level = level; [self setNeedsDisplay]; }

- (void)layoutSubviews {
    [super layoutSubviews];
    [self _updateShackle];
}

- (void)_updateShackle {
    _shackle.hidden = (_kind != DIIconLock);
    if (_shackle.hidden) return;
    CGFloat w = self.bounds.size.width, h = self.bounds.size.height, s = MIN(w, h);
    CGFloat ox = (w - s) / 2.0, oy = (h - s) / 2.0;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    _shackle.frame = self.bounds;
    UIBezierPath *p = [UIBezierPath bezierPath];
    [p moveToPoint:CGPointMake(ox + s * 0.33, oy + s * 0.48)];
    [p addLineToPoint:CGPointMake(ox + s * 0.33, oy + s * 0.32)];
    [p addArcWithCenter:CGPointMake(ox + s * 0.5, oy + s * 0.32) radius:s * 0.17
             startAngle:M_PI endAngle:0 clockwise:YES];
    [p addLineToPoint:CGPointMake(ox + s * 0.67, oy + s * 0.48)];
    _shackle.path = p.CGPath;
    _shackle.lineWidth = s * 0.1;
    _shackle.strokeColor = _tint.CGColor;
    [CATransaction commit];
}

- (void)setLockOpen:(BOOL)open animated:(BOOL)animated {
    CGFloat s = MIN(self.bounds.size.width, self.bounds.size.height);
    CATransform3D t = open ? CATransform3DMakeTranslation(0, -s * 0.16, 0) : CATransform3DIdentity;
    if (animated) {
        CALayer *pres = (CALayer *)_shackle.presentationLayer ?: _shackle;
        CASpringAnimation *a = [CASpringAnimation animationWithKeyPath:@"transform"];
        a.fromValue = [NSValue valueWithCATransform3D:pres.transform];
        a.toValue = [NSValue valueWithCATransform3D:t];
        a.mass = 1; a.stiffness = 320; a.damping = 11;
        a.duration = a.settlingDuration;
        [_shackle addAnimation:a forKey:@"open"];
    }
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    _shackle.transform = t;
    [CATransaction commit];
}

- (void)drawRect:(CGRect)rect {
    CGFloat w = self.bounds.size.width, h = self.bounds.size.height, s = MIN(w, h);
    CGFloat ox = (w - s) / 2.0, oy = (h - s) / 2.0;
#define P(x, y) CGPointMake(ox + (x) * s, oy + (y) * s)
#define R(x, y, ww, hh) CGRectMake(ox + (x) * s, oy + (y) * s, (ww) * s, (hh) * s)
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    [_tint setFill];
    [_tint setStroke];

    switch (_kind) {
        case DIIconStopwatch: {
            UIBezierPath *c = [UIBezierPath bezierPathWithArcCenter:P(0.5, 0.57) radius:s * 0.35
                                                         startAngle:0 endAngle:2 * M_PI clockwise:YES];
            c.lineWidth = s * 0.1;
            [c stroke];
            [[UIBezierPath bezierPathWithRoundedRect:R(0.38, 0.02, 0.24, 0.1) cornerRadius:s * 0.04] fill];
            [[UIBezierPath bezierPathWithRoundedRect:R(0.46, 0.1, 0.08, 0.1) cornerRadius:s * 0.02] fill];
            UIBezierPath *hand = [UIBezierPath bezierPath];
            [hand moveToPoint:P(0.5, 0.57)];
            [hand addLineToPoint:P(0.5, 0.37)];
            hand.lineWidth = s * 0.1;
            hand.lineCapStyle = kCGLineCapRound;
            [hand stroke];
            break;
        }
        case DIIconBell:
        case DIIconBellSlash: {
            UIBezierPath *b = [UIBezierPath bezierPath];
            [b moveToPoint:P(0.15, 0.75)];
            [b addLineToPoint:P(0.24, 0.63)];
            [b addLineToPoint:P(0.24, 0.45)];
            [b addCurveToPoint:P(0.76, 0.45) controlPoint1:P(0.24, 0.11) controlPoint2:P(0.76, 0.11)];
            [b addLineToPoint:P(0.76, 0.63)];
            [b addLineToPoint:P(0.85, 0.75)];
            [b closePath];
            b.lineJoinStyle = kCGLineJoinRound;
            b.lineWidth = s * 0.04;
            [b fill];
            [b stroke];
            [[UIBezierPath bezierPathWithOvalInRect:R(0.39, 0.78, 0.22, 0.15)] fill];
            [[UIBezierPath bezierPathWithOvalInRect:R(0.445, 0.07, 0.11, 0.11)] fill];
            if (_kind == DIIconBellSlash) {
                UIBezierPath *sl = [UIBezierPath bezierPath];
                [sl moveToPoint:P(0.1, 0.08)];
                [sl addLineToPoint:P(0.9, 0.94)];
                sl.lineCapStyle = kCGLineCapRound;
                CGContextSaveGState(ctx);
                CGContextSetBlendMode(ctx, kCGBlendModeClear);
                sl.lineWidth = s * 0.24;
                [sl stroke];
                CGContextRestoreGState(ctx);
                sl.lineWidth = s * 0.1;
                [sl stroke];
            }
            break;
        }
        case DIIconBattery: {
            // uses the full (wide) rect
            CGFloat lw = MAX(1.0, h * 0.08);
            CGRect body = CGRectMake(lw / 2, h * 0.14 + lw / 2, w * 0.88 - lw, h * 0.72 - lw);
            UIBezierPath *bp = [UIBezierPath bezierPathWithRoundedRect:body cornerRadius:h * 0.2];
            bp.lineWidth = lw;
            [[_tint colorWithAlphaComponent:0.4] setStroke];
            [bp stroke];
            [[_tint colorWithAlphaComponent:0.4] setFill];
            [[UIBezierPath bezierPathWithRoundedRect:CGRectMake(w * 0.91, h * 0.37, w * 0.07, h * 0.26)
                                        cornerRadius:h * 0.06] fill];
            CGFloat lv = MAX(0.08, MIN(1.0, _level));
            CGRect in = CGRectInset(body, lw * 1.4, lw * 1.4);
            in.size.width *= lv;
            [_tint setFill];
            [[UIBezierPath bezierPathWithRoundedRect:in cornerRadius:h * 0.1] fill];
            break;
        }
        case DIIconBolt: {
            UIBezierPath *b = [UIBezierPath bezierPath];
            [b moveToPoint:P(0.58, 0.04)];
            [b addLineToPoint:P(0.2, 0.56)];
            [b addLineToPoint:P(0.47, 0.56)];
            [b addLineToPoint:P(0.4, 0.96)];
            [b addLineToPoint:P(0.8, 0.42)];
            [b addLineToPoint:P(0.53, 0.42)];
            [b closePath];
            b.lineJoinStyle = kCGLineJoinRound;
            b.lineWidth = s * 0.05;
            [b fill];
            [b stroke];
            break;
        }
        case DIIconLock: {
            [[UIBezierPath bezierPathWithRoundedRect:R(0.2, 0.46, 0.6, 0.46) cornerRadius:s * 0.1] fill];
            break;
        }
        case DIIconPlay: {
            UIBezierPath *t = [UIBezierPath bezierPath];
            [t moveToPoint:P(0.26, 0.14)];
            [t addLineToPoint:P(0.26, 0.86)];
            [t addLineToPoint:P(0.86, 0.5)];
            [t closePath];
            t.lineJoinStyle = kCGLineJoinRound;
            t.lineWidth = s * 0.08;
            [t fill];
            [t stroke];
            break;
        }
        case DIIconPause: {
            [[UIBezierPath bezierPathWithRoundedRect:R(0.22, 0.14, 0.2, 0.72) cornerRadius:s * 0.05] fill];
            [[UIBezierPath bezierPathWithRoundedRect:R(0.58, 0.14, 0.2, 0.72) cornerRadius:s * 0.05] fill];
            break;
        }
        case DIIconNext:
        case DIIconPrev: {
            BOOL n = (_kind == DIIconNext);
            for (int i = 0; i < 2; i++) {
                CGFloat x0 = 0.08 + i * 0.42;
                UIBezierPath *t = [UIBezierPath bezierPath];
                if (n) {
                    [t moveToPoint:P(x0, 0.2)];
                    [t addLineToPoint:P(x0, 0.8)];
                    [t addLineToPoint:P(x0 + 0.42, 0.5)];
                } else {
                    [t moveToPoint:P(x0 + 0.42, 0.2)];
                    [t addLineToPoint:P(x0 + 0.42, 0.8)];
                    [t addLineToPoint:P(x0, 0.5)];
                }
                [t closePath];
                t.lineJoinStyle = kCGLineJoinRound;
                t.lineWidth = s * 0.06;
                [t fill];
                [t stroke];
            }
            break;
        }
        case DIIconNote: {
            CGContextSaveGState(ctx);
            CGContextTranslateCTM(ctx, ox + s * 0.33, oy + s * 0.76);
            CGContextRotateCTM(ctx, -0.35);
            [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(-s * 0.17, -s * 0.12, s * 0.34, s * 0.24)] fill];
            CGContextRestoreGState(ctx);
            [[UIBezierPath bezierPathWithRoundedRect:R(0.43, 0.1, 0.09, 0.66) cornerRadius:s * 0.03] fill];
            UIBezierPath *f = [UIBezierPath bezierPath];
            [f moveToPoint:P(0.48, 0.12)];
            [f addCurveToPoint:P(0.78, 0.48) controlPoint1:P(0.62, 0.2) controlPoint2:P(0.9, 0.3)];
            f.lineWidth = s * 0.09;
            f.lineCapStyle = kCGLineCapRound;
            [f stroke];
            break;
        }
        case DIIconDot: {
            [[UIBezierPath bezierPathWithOvalInRect:R(0.25, 0.25, 0.5, 0.5)] fill];
            break;
        }
        default: break;
    }
#undef P
#undef R
}
@end

// =============================================================================
#pragma mark - Equalizer (audio waveform)

@interface DIEqualizerView : UIView
@property (nonatomic, strong) UIColor *color;
- (void)setPlaying:(BOOL)playing;
@end

@implementation DIEqualizerView {
    NSMutableArray<CALayer *> *_bars;
    BOOL _playing;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.userInteractionEnabled = NO;
        _color = [UIColor whiteColor];
        _bars = [NSMutableArray array];
        for (int i = 0; i < 4; i++) {
            CALayer *b = [CALayer layer];
            b.backgroundColor = _color.CGColor;
            [self.layer addSublayer:b];
            [_bars addObject:b];
        }
    }
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = self.bounds.size.width, h = self.bounds.size.height;
    CGFloat bw = w / 7.0, gap = (w - 4 * bw) / 3.0;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    for (NSUInteger i = 0; i < _bars.count; i++) {
        CALayer *b = _bars[i];
        b.bounds = CGRectMake(0, 0, bw, h);
        b.position = CGPointMake(bw / 2 + i * (bw + gap), h / 2);
        b.cornerRadius = bw / 2;
    }
    [CATransaction commit];
}

- (void)setColor:(UIColor *)color {
    _color = color ?: [UIColor whiteColor];
    [CATransaction begin];
    [CATransaction setAnimationDuration:0.4];
    for (CALayer *b in _bars) b.backgroundColor = _color.CGColor;
    [CATransaction commit];
}

- (void)setPlaying:(BOOL)playing {
    if (playing == _playing && (!playing || [_bars.firstObject animationForKey:@"eq"])) return;
    _playing = playing;
    static const double kDur[4] = {0.42, 0.31, 0.47, 0.36};
    static const double kLow[4] = {0.30, 0.45, 0.25, 0.40};
    for (NSUInteger i = 0; i < _bars.count; i++) {
        CALayer *b = _bars[i];
        [b removeAnimationForKey:@"eq"];
        if (playing) {
            CABasicAnimation *a = [CABasicAnimation animationWithKeyPath:@"transform.scale.y"];
            a.fromValue = @(kLow[i]);
            a.toValue = @(1.0);
            a.duration = kDur[i];
            a.autoreverses = YES;
            a.repeatCount = HUGE_VALF;
            a.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
            a.timeOffset = 0.13 * i;
            a.removedOnCompletion = NO;
            [b addAnimation:a forKey:@"eq"];
        }
        [CATransaction begin];
        [CATransaction setDisableActions:YES];
        b.transform = CATransform3DMakeScale(1, playing ? 1.0 : 0.28, 1);
        [CATransaction commit];
    }
}
@end

// =============================================================================
#pragma mark - Banner model

@interface DIBanner : NSObject
@property (nonatomic) CGFloat width;
@property (nonatomic) DIIcon leftIcon;
@property (nonatomic, strong) UIColor *leftIconColor;
@property (nonatomic, copy) NSString *leftText;
@property (nonatomic, strong) UIColor *leftTextColor;
@property (nonatomic, copy) NSString *rightText;
@property (nonatomic, strong) UIColor *rightTextColor;
@property (nonatomic) DIIcon rightIcon;
@property (nonatomic, strong) UIColor *rightIconColor;
@property (nonatomic) CGFloat level;
@property (nonatomic) BOOL unlock;
@property (nonatomic) NSTimeInterval duration;
@end
@implementation DIBanner
@end

// =============================================================================
#pragma mark - Island view

typedef NS_ENUM(NSInteger, DIState) {
    DIStateIdle = 0, DIStateSW, DIStateMusic, DIStateBanner, DIStateExpIdle, DIStateExpSW, DIStateExpMusic,
};

@interface DIPill : UIView
@property (nonatomic, readonly) DIIconView *bannerIcon;
@property (nonatomic, readonly) UIButton *openButton, *prevButton, *playButton, *nextButton;
- (void)setGlass:(BOOL)glass animated:(BOOL)animated;
- (void)layoutForState:(DIState)st size:(CGSize)sz;
- (void)animateCornerRadius:(CGFloat)r;
- (void)pulse;
- (void)configureBanner:(DIBanner *)b;
- (void)setStopwatchCompact:(NSString *)compact full:(NSString *)full running:(BOOL)running;
- (void)setMusicTitle:(NSString *)title artist:(NSString *)artist artwork:(UIImage *)art
                color:(UIColor *)color playing:(BOOL)playing;
- (void)setBatteryLevel:(float)level charging:(BOOL)charging;
@end

static UILabel *DILabel(CGFloat size, CGFloat weight, UIColor *color, BOOL mono) {
    UILabel *l = [[UILabel alloc] initWithFrame:CGRectZero];
    l.font = mono ? [UIFont monospacedDigitSystemFontOfSize:size weight:weight]
                  : [UIFont systemFontOfSize:size weight:weight];
    l.textColor = color;
    l.backgroundColor = [UIColor clearColor];
    l.adjustsFontSizeToFitWidth = YES;
    l.minimumScaleFactor = 0.7;
    return l;
}

static UIButton *DIIconButton(DIIcon icon, CGFloat iconSize, DIIconView **outIcon) {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeCustom];
    b.frame = CGRectMake(0, 0, 44, 44);
    DIIconView *iv = [[DIIconView alloc] initWithFrame:CGRectMake((44 - iconSize) / 2, (44 - iconSize) / 2,
                                                                 iconSize, iconSize)];
    [iv setKind:icon color:[UIColor whiteColor]];
    iv.autoresizingMask = (UIViewAutoresizingFlexibleLeftMargin | UIViewAutoresizingFlexibleRightMargin | UIViewAutoresizingFlexibleTopMargin | UIViewAutoresizingFlexibleBottomMargin);
    [b addSubview:iv];
    b.showsTouchWhenHighlighted = YES;
    if (outIcon) *outIcon = iv;
    return b;
}

@implementation DIPill {
    UIView *_black;
    UIVisualEffectView *_blur;
    UIView *_tintView, *_gloss;
    UIView *_gSW, *_gMusic, *_gBanner, *_gExpIdle, *_gExpSW, *_gExpMusic;
    // compact stopwatch
    DIIconView *_swIcon; UILabel *_swLabel;
    // compact music
    UIImageView *_mArt; DIIconView *_mNote; DIEqualizerView *_mEq;
    // banner
    DIIconView *_bIcon, *_bRIcon; UILabel *_bLeft, *_bRight;
    // expanded idle
    UILabel *_eiDate, *_eiSub, *_eiPct; DIIconView *_eiBatt, *_eiBolt;
    // expanded stopwatch
    DIIconView *_esIcon; UILabel *_esTitle, *_esTime, *_esState;
    // expanded music
    UIImageView *_emArt; DIIconView *_emNote, *_emPlayIcon; UILabel *_emTitle, *_emArtist; DIEqualizerView *_emEq;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.backgroundColor = [UIColor clearColor];
        self.layer.masksToBounds = YES;
        self.layer.cornerRadius = kH / 2.0;
        self.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.22].CGColor;
        UIViewAutoresizing flex = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;

        // --- backgrounds: true black (Apple) or frosted glass -------------------
        _black = [[UIView alloc] initWithFrame:self.bounds];
        _black.backgroundColor = [UIColor blackColor];
        _black.autoresizingMask = flex;
        [self addSubview:_black];

        _blur = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleDark]];
        _blur.frame = self.bounds;
        _blur.autoresizingMask = flex;
        [self addSubview:_blur];

        _tintView = [[UIView alloc] initWithFrame:self.bounds];
        _tintView.autoresizingMask = flex;
        _tintView.backgroundColor = [UIColor colorWithWhite:0 alpha:0.22];
        [self addSubview:_tintView];

        _gloss = [[UIView alloc] initWithFrame:CGRectMake(0, 0, frame.size.width, frame.size.height * 0.5)];
        _gloss.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleBottomMargin;
        _gloss.backgroundColor = [UIColor colorWithWhite:1 alpha:0.07];
        [self addSubview:_gloss];

        for (UIView *v in @[_black, _blur, _tintView, _gloss]) v.userInteractionEnabled = NO;

        // --- content groups ------------------------------------------------------
        _gSW = [UIView new]; _gMusic = [UIView new]; _gBanner = [UIView new];
        _gExpIdle = [UIView new]; _gExpSW = [UIView new]; _gExpMusic = [UIView new];
        for (UIView *g in @[_gSW, _gMusic, _gBanner, _gExpIdle, _gExpSW, _gExpMusic]) {
            g.alpha = 0;
            g.backgroundColor = [UIColor clearColor];
            [self addSubview:g];
        }
        _gSW.userInteractionEnabled = _gMusic.userInteractionEnabled = _gBanner.userInteractionEnabled = NO;
        _gExpIdle.userInteractionEnabled = NO;

        // compact stopwatch
        _swIcon = [DIIconView new]; [_swIcon setKind:DIIconStopwatch color:DIOrange()];
        _swLabel = DILabel(14, UIFontWeightSemibold, DIOrange(), YES);
        _swLabel.textAlignment = NSTextAlignmentRight;
        [_gSW addSubview:_swIcon]; [_gSW addSubview:_swLabel];

        // compact music
        _mArt = [UIImageView new];
        _mArt.contentMode = UIViewContentModeScaleAspectFill;
        _mArt.layer.cornerRadius = 5; _mArt.layer.masksToBounds = YES;
        _mNote = [DIIconView new]; [_mNote setKind:DIIconNote color:[UIColor whiteColor]];
        _mEq = [DIEqualizerView new];
        [_gMusic addSubview:_mArt]; [_gMusic addSubview:_mNote]; [_gMusic addSubview:_mEq];

        // banner
        _bIcon = [DIIconView new]; _bRIcon = [DIIconView new];
        _bLeft = DILabel(14, UIFontWeightSemibold, [UIColor whiteColor], NO);
        _bRight = DILabel(14, UIFontWeightSemibold, [UIColor whiteColor], YES);
        _bRight.textAlignment = NSTextAlignmentRight;
        for (UIView *v in @[_bIcon, _bLeft, _bRight, _bRIcon]) [_gBanner addSubview:v];

        // expanded idle
        _eiDate = DILabel(17, UIFontWeightSemibold, [UIColor whiteColor], NO);
        _eiSub = DILabel(12, UIFontWeightMedium, DIGray(), NO);
        _eiSub.text = @"Maintenir : style noir / verre";
        _eiPct = DILabel(15, UIFontWeightSemibold, [UIColor whiteColor], YES);
        _eiPct.textAlignment = NSTextAlignmentRight;
        _eiBatt = [DIIconView new]; [_eiBatt setKind:DIIconBattery color:[UIColor whiteColor]];
        _eiBolt = [DIIconView new]; [_eiBolt setKind:DIIconBolt color:DIGreen()];
        for (UIView *v in @[_eiDate, _eiSub, _eiPct, _eiBatt, _eiBolt]) [_gExpIdle addSubview:v];

        // expanded stopwatch
        _esIcon = [DIIconView new]; [_esIcon setKind:DIIconStopwatch color:DIOrange()];
        _esTitle = DILabel(15, UIFontWeightSemibold, [UIColor whiteColor], NO);
        _esTitle.text = @"Chronomètre";
        _esState = DILabel(12, UIFontWeightMedium, DIGray(), NO);
        _esTime = DILabel(38, UIFontWeightLight, DIOrange(), YES);
        _esTime.textAlignment = NSTextAlignmentRight;
        _openButton = [UIButton buttonWithType:UIButtonTypeCustom];
        [_openButton setTitle:@"Ouvrir" forState:UIControlStateNormal];
        [_openButton setTitleColor:DIOrange() forState:UIControlStateNormal];
        _openButton.titleLabel.font = [UIFont systemFontOfSize:14 weight:UIFontWeightSemibold];
        _openButton.backgroundColor = [DIOrange() colorWithAlphaComponent:0.2];
        _openButton.layer.cornerRadius = 14;
        _openButton.showsTouchWhenHighlighted = YES;
        for (UIView *v in @[_esIcon, _esTitle, _esState, _esTime, _openButton]) [_gExpSW addSubview:v];

        // expanded music
        _emArt = [UIImageView new];
        _emArt.contentMode = UIViewContentModeScaleAspectFill;
        _emArt.layer.cornerRadius = 12; _emArt.layer.masksToBounds = YES;
        _emArt.backgroundColor = [UIColor colorWithWhite:0.18 alpha:1];
        _emNote = [DIIconView new]; [_emNote setKind:DIIconNote color:DIGray()];
        _emTitle = DILabel(15, UIFontWeightSemibold, [UIColor whiteColor], NO);
        _emArtist = DILabel(13, UIFontWeightRegular, DIGray(), NO);
        _emTitle.adjustsFontSizeToFitWidth = NO; _emArtist.adjustsFontSizeToFitWidth = NO;
        _emEq = [DIEqualizerView new];
        _prevButton = DIIconButton(DIIconPrev, 22, NULL);
        DIIconView *pi = nil;
        _playButton = DIIconButton(DIIconPause, 26, &pi);
        _emPlayIcon = pi;
        _nextButton = DIIconButton(DIIconNext, 22, NULL);
        for (UIView *v in @[_emArt, _emNote, _emTitle, _emArtist, _emEq, _prevButton, _playButton, _nextButton])
            [_gExpMusic addSubview:v];
    }
    return self;
}

- (DIIconView *)bannerIcon { return _bIcon; }

- (void)setGlass:(BOOL)glass animated:(BOOL)animated {
    void (^work)(void) = ^{
        self->_black.alpha = glass ? 0 : 1;
        self->_blur.alpha = glass ? 1 : 0;
        self->_tintView.alpha = glass ? 1 : 0;
        self->_gloss.alpha = glass ? 1 : 0;
    };
    self.layer.borderWidth = glass ? 1.0 : 0.0;
    if (animated) [UIView animateWithDuration:0.35 animations:work];
    else work();
}

- (void)animateCornerRadius:(CGFloat)r {
    CALayer *l = self.layer;
    CALayer *pres = (CALayer *)l.presentationLayer;
    CGFloat from = pres ? pres.cornerRadius : l.cornerRadius;
    l.cornerRadius = r;
    if (fabs(from - r) < 0.5) return;
    CASpringAnimation *a = [CASpringAnimation animationWithKeyPath:@"cornerRadius"];
    a.fromValue = @(from);
    a.toValue = @(r);
    a.mass = 1; a.stiffness = 210; a.damping = 24;
    a.duration = a.settlingDuration;
    [l addAnimation:a forKey:@"cornerRadius"];
}

- (void)pulse {
    CAKeyframeAnimation *k = [CAKeyframeAnimation animationWithKeyPath:@"transform.scale"];
    k.values = @[@1.0, @1.075, @0.985, @1.0];
    k.keyTimes = @[@0, @0.35, @0.72, @1];
    k.duration = 0.5;
    k.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseOut];
    [self.layer addAnimation:k forKey:@"pulse"];
}

- (void)configureBanner:(DIBanner *)b {
    [_bIcon setKind:b.leftIcon color:b.leftIconColor];
    [_bIcon setLockOpen:NO animated:NO];
    _bLeft.text = b.leftText;
    _bLeft.textColor = b.leftTextColor ?: [UIColor whiteColor];
    _bRight.text = b.rightText;
    _bRight.textColor = b.rightTextColor ?: [UIColor whiteColor];
    [_bRIcon setKind:b.rightIcon color:b.rightIconColor];
    _bRIcon.level = b.level;
}

- (void)setStopwatchCompact:(NSString *)compact full:(NSString *)full running:(BOOL)running {
    _swLabel.text = compact;
    _esTime.text = full;
    UIColor *c = running ? DIOrange() : DIGray();
    _swLabel.textColor = c;
    _esTime.textColor = running ? DIOrange() : [UIColor whiteColor];
    [_swIcon setKind:DIIconStopwatch color:c];
    _esState.text = running ? @"En cours" : @"En pause";
}

- (void)setMusicTitle:(NSString *)title artist:(NSString *)artist artwork:(UIImage *)art
                color:(UIColor *)color playing:(BOOL)playing {
    _mArt.image = art; _emArt.image = art;
    _mNote.hidden = (art != nil); _emNote.hidden = (art != nil);
    _emTitle.text = title.length ? title : @"Lecture en cours";
    _emArtist.text = artist ?: @"";
    UIColor *eq = color ?: [UIColor whiteColor];
    _mEq.color = eq; _emEq.color = eq;
    [_mEq setPlaying:playing];
    [_emEq setPlaying:playing];
    [_emPlayIcon setKind:(playing ? DIIconPause : DIIconPlay) color:[UIColor whiteColor]];
}

- (void)setBatteryLevel:(float)level charging:(BOOL)charging {
    NSDateFormatter *f = [NSDateFormatter new];
    f.locale = [NSLocale currentLocale];
    [f setLocalizedDateFormatFromTemplate:@"EEEEdMMMM"];
    NSString *d = [f stringFromDate:[NSDate date]];
    if (d.length) d = [[[d substringToIndex:1] uppercaseString] stringByAppendingString:[d substringFromIndex:1]];
    _eiDate.text = d;
    UIColor *c = charging ? DIGreen() : (level >= 0 && level <= 0.2f ? DIRed() : [UIColor whiteColor]);
    [_eiBatt setKind:DIIconBattery color:c];
    _eiBatt.level = level < 0 ? 1 : level;
    _eiPct.text = level < 0 ? @"" : [NSString stringWithFormat:@"%d %%", (int)roundf(level * 100)];
    _eiPct.textColor = c;
    _eiBolt.hidden = !charging;
}

static void DICenter(UIView *v, CGFloat x, CGFloat cy, CGFloat w, CGFloat h) {
    v.frame = CGRectMake(x, round(cy - h / 2.0), w, h);
}

- (void)layoutForState:(DIState)st size:(CGSize)sz {
    CGFloat w = sz.width, h = sz.height, cy = h / 2.0;
    CGRect b = CGRectMake(0, 0, w, h);
    UIView *active = nil;
    switch (st) {
        case DIStateSW:       active = _gSW; break;
        case DIStateMusic:    active = _gMusic; break;
        case DIStateBanner:   active = _gBanner; break;
        case DIStateExpIdle:  active = _gExpIdle; break;
        case DIStateExpSW:    active = _gExpSW; break;
        case DIStateExpMusic: active = _gExpMusic; break;
        default: break;
    }
    for (UIView *g in @[_gSW, _gMusic, _gBanner, _gExpIdle, _gExpSW, _gExpMusic]) {
        BOOL on = (g == active);
        g.transform = CGAffineTransformIdentity;
        g.frame = b;
        g.alpha = on ? 1 : 0;
        if (!on) g.transform = CGAffineTransformMakeScale(0.86, 0.86);
    }

    // compact stopwatch: icon leading, time trailing (camera zone in the middle)
    DICenter(_swIcon, 11, cy, 17, 17);
    DICenter(_swLabel, w - 12 - 90, cy, 90, h);

    // compact music: artwork leading, waveform trailing
    DICenter(_mArt, 7, cy, 20, 20);
    DICenter(_mNote, 9, cy, 16, 16);
    DICenter(_mEq, w - 14 - 18, cy, 18, 13);

    // banner
    CGFloat lx = 14;
    if (_bIcon.kind != DIIconNone) { DICenter(_bIcon, 11, cy, 18, 18); lx = 36; }
    CGFloat rx = w - 12;
    if (_bRIcon.kind != DIIconNone) {
        CGFloat iw = (_bRIcon.kind == DIIconBattery) ? 25 : 16;
        CGFloat ih = (_bRIcon.kind == DIIconBattery) ? 12 : 16;
        DICenter(_bRIcon, rx - iw, cy, iw, ih);
        rx -= iw + 6;
    }
    DICenter(_bLeft, lx, cy, MAX(0, w * 0.55 - lx), h);
    DICenter(_bRight, w * 0.45, cy, MAX(0, rx - w * 0.45), h);

    // expanded idle
    _eiDate.frame = CGRectMake(20, 15, w - 130, 22);
    _eiSub.frame = CGRectMake(20, 38, w - 130, 17);
    DICenter(_eiBatt, w - 20 - 27, h / 2, 27, 13);
    DICenter(_eiPct, w - 20 - 27 - 6 - 50, h / 2, 50, 20);
    DICenter(_eiBolt, w - 20 - 27 - 6 - 50 - 14, h / 2, 12, 14);

    // expanded stopwatch
    _esIcon.frame = CGRectMake(18, 14, 22, 22);
    _esTitle.frame = CGRectMake(46, 14, 110, 22);
    _esState.frame = CGRectZero;   // state is shown by the time colour (orange = running, white = paused)
    _openButton.frame = CGRectMake(18, h - 14 - 28, 78, 28);
    DICenter(_esTime, w - 18 - 175, h / 2 + 2, 175, 46);

    // expanded music
    _emArt.frame = CGRectMake(18, 18, 56, 56);
    DICenter(_emNote, 18 + 14, 18 + 28, 28, 28);
    _emTitle.frame = CGRectMake(86, 24, w - 86 - 52, 20);
    _emArtist.frame = CGRectMake(86, 46, w - 86 - 52, 18);
    DICenter(_emEq, w - 20 - 22, 35, 22, 17);
    CGFloat by = h - 34;
    _prevButton.center = CGPointMake(w / 2 - 78, by);
    _playButton.center = CGPointMake(w / 2, by);
    _nextButton.center = CGPointMake(w / 2 + 78, by);
}
@end

// =============================================================================
#pragma mark - Bubble (secondary activity, split island)

@interface DIBubble : UIView
@property (nonatomic, readonly) DIEqualizerView *eq;
- (void)setGlass:(BOOL)glass;
@end

@implementation DIBubble {
    UIView *_black;
    UIVisualEffectView *_blur;
}
- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.userInteractionEnabled = NO;
        self.layer.cornerRadius = kH / 2.0;
        self.layer.masksToBounds = YES;
        self.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.22].CGColor;
        UIViewAutoresizing flex = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        _black = [[UIView alloc] initWithFrame:self.bounds];
        _black.backgroundColor = [UIColor blackColor];
        _black.autoresizingMask = flex;
        [self addSubview:_black];
        _blur = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleDark]];
        _blur.frame = self.bounds;
        _blur.autoresizingMask = flex;
        [self addSubview:_blur];
        _eq = [[DIEqualizerView alloc] initWithFrame:CGRectMake(0, 0, 14, 11)];
        _eq.autoresizingMask = (UIViewAutoresizingFlexibleLeftMargin | UIViewAutoresizingFlexibleRightMargin | UIViewAutoresizingFlexibleTopMargin | UIViewAutoresizingFlexibleBottomMargin);
        _eq.center = CGPointMake(frame.size.width / 2, frame.size.height / 2);
        [self addSubview:_eq];
    }
    return self;
}
- (void)setGlass:(BOOL)glass {
    _black.alpha = glass ? 0 : 1;
    _blur.alpha = glass ? 1 : 0;
    self.layer.borderWidth = glass ? 1 : 0;
}
@end

// =============================================================================
#pragma mark - Windows

@interface DIRootVC : UIViewController
@property (nonatomic) BOOL interactive;
@end
@implementation DIRootVC
- (void)loadView {
    UIView *v = [[UIView alloc] initWithFrame:CGRectMake(0, 0, kIdleW, kH)];
    v.backgroundColor = [UIColor clearColor];
    v.userInteractionEnabled = self.interactive;
    self.view = v;
}
- (BOOL)shouldAutorotate { return NO; }
- (UIInterfaceOrientationMask)supportedInterfaceOrientations { return UIInterfaceOrientationMaskPortrait; }
@end

static UIWindow *DIMakeWindow(BOOL interactive, UIWindowLevel level) {
    UIWindow *w = [[UIWindow alloc] initWithFrame:CGRectMake(0, kTop, kIdleW, kH)];
    w.windowLevel = level;
    w.backgroundColor = [UIColor clearColor];
    w.userInteractionEnabled = interactive;
    DIRootVC *vc = [DIRootVC new];
    vc.interactive = interactive;
    w.rootViewController = vc;
    if ([w respondsToSelector:@selector(_setSecure:)]) [w _setSecure:YES];   // visible on lock screen
    w.hidden = NO;
    return w;
}

// =============================================================================
#pragma mark - MediaRemote (system-wide now playing: Musique, Spotify, YouTube…)

typedef void (*MRGetInfoFn)(dispatch_queue_t, void (^)(CFDictionaryRef));
typedef void (*MRRegisterFn)(dispatch_queue_t);
typedef Boolean (*MRSendFn)(unsigned int, CFDictionaryRef);
typedef void (*MRIsPlayingFn)(dispatch_queue_t, void (^)(Boolean));

static MRGetInfoFn   MRGetInfo;
static MRRegisterFn  MRRegister;
static MRSendFn      MRSend;
static MRIsPlayingFn MRIsPlaying;
static NSString *kMRTitle, *kMRArtist, *kMRArtwork, *kMRRate;

enum { kMRTogglePlayPause = 2, kMRNextTrack = 4, kMRPreviousTrack = 5 };

static NSString *DIMRString(void *h, const char *sym) {
    CFStringRef *p = h ? (CFStringRef *)dlsym(h, sym) : NULL;
    if (p && *p) return (__bridge NSString *)*p;
    return [NSString stringWithUTF8String:sym];
}

static void DIMRLoad(void) {
    void *h = dlopen("/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote", RTLD_LAZY);
    if (h) {
        MRGetInfo = (MRGetInfoFn)dlsym(h, "MRMediaRemoteGetNowPlayingInfo");
        MRRegister = (MRRegisterFn)dlsym(h, "MRMediaRemoteRegisterForNowPlayingNotifications");
        MRSend = (MRSendFn)dlsym(h, "MRMediaRemoteSendCommand");
        MRIsPlaying = (MRIsPlayingFn)dlsym(h, "MRMediaRemoteGetNowPlayingApplicationIsPlaying");
    }
    kMRTitle = DIMRString(h, "kMRMediaRemoteNowPlayingInfoTitle");
    kMRArtist = DIMRString(h, "kMRMediaRemoteNowPlayingInfoArtist");
    kMRArtwork = DIMRString(h, "kMRMediaRemoteNowPlayingInfoArtworkData");
    kMRRate = DIMRString(h, "kMRMediaRemoteNowPlayingInfoPlaybackRate");
    DILog(@"MediaRemote %@ (info=%d send=%d)", h ? @"ok" : @"absent", MRGetInfo != NULL, MRSend != NULL);
}

// =============================================================================
#pragma mark - Controller (SpringBoard)

@interface DIController : NSObject
+ (instancetype)shared;
- (void)setup;
@end

@implementation DIController {
    UIWindow *_window, *_bubbleWindow;
    DIPill *_pill;
    DIBubble *_bubble;
    BOOL _glass, _expanded, _bubbleShown;
    DIState _state;
    DIBanner *_banner;
    NSTimer *_bannerTimer, *_expandTimer, *_ticker;
    // stopwatch
    int _swMode; uint64_t _swVal;
    // music
    BOOL _mPlaying; NSString *_mTitle, *_mArtist; UIImage *_mArt; UIColor *_mColor; NSUInteger _mArtHash;
    // battery / system
    BOOL _lowWarned; uint64_t _lockState; BOOL _ready;
}

+ (instancetype)shared {
    static DIController *c;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ c = [DIController new]; });
    return c;
}

- (CGFloat)screenW { return [UIScreen mainScreen].bounds.size.width; }

- (void)setup {
    if (_window) return;
    DILog(@"setup start");
    _glass = [[NSUserDefaults standardUserDefaults] boolForKey:@"DI10Glass"];

    _bubbleWindow = DIMakeWindow(NO, (UIWindowLevel)99999);
    _bubble = [[DIBubble alloc] initWithFrame:CGRectMake(0, 0, kH, kH)];
    _bubble.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [_bubble setGlass:_glass];
    [_bubbleWindow.rootViewController.view addSubview:_bubble];
    _bubbleWindow.alpha = 0;

    _window = DIMakeWindow(YES, (UIWindowLevel)100000);
    _pill = [[DIPill alloc] initWithFrame:CGRectMake(0, 0, kIdleW, kH)];
    [_pill setGlass:_glass animated:NO];
    [_window.rootViewController.view addSubview:_pill];

    UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(_tap:)];
    UILongPressGestureRecognizer *lp = [[UILongPressGestureRecognizer alloc] initWithTarget:self
                                                                                   action:@selector(_longPress:)];
    lp.minimumPressDuration = 0.55;
    [tap requireGestureRecognizerToFail:lp];
    [_pill addGestureRecognizer:tap];
    [_pill addGestureRecognizer:lp];

    [_pill.openButton addTarget:self action:@selector(_openClock) forControlEvents:UIControlEventTouchUpInside];
    [_pill.prevButton addTarget:self action:@selector(_prev) forControlEvents:UIControlEventTouchUpInside];
    [_pill.playButton addTarget:self action:@selector(_playPause) forControlEvents:UIControlEventTouchUpInside];
    [_pill.nextButton addTarget:self action:@selector(_next) forControlEvents:UIControlEventTouchUpInside];

    [self _render:NO];
    DILog(@"window visible");

    [self _setupBattery];
    [self _setupMusic];
    [self _setupStopwatch];
    [self _setupSystemNotifications];

    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.2 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        self->_ready = YES;
        DIBanner *b = [DIBanner new];
        b.width = 200; b.leftIcon = DIIconDot; b.leftIconColor = DIBlue();
        b.leftText = @"Dynamic Island"; b.duration = 2.2;
        [self _showBanner:b];
    });
    DILog(@"setup done");
}

// ---- state → layout ---------------------------------------------------------

- (BOOL)_swActive { return _swMode != DISWNone; }
- (BOOL)_musicActive { return _mPlaying; }

- (void)_render:(BOOL)animated {
    CGFloat sw = [self screenW], ew = sw - 16;
    DIState st;
    CGSize sz;
    if (_banner) {
        st = DIStateBanner; sz = CGSizeMake(_banner.width, kH);
    } else if (_expanded) {
        if ([self _swActive])         { st = DIStateExpSW;    sz = CGSizeMake(ew, 84); }
        else if ([self _musicActive]) { st = DIStateExpMusic; sz = CGSizeMake(ew, 150); }
        else                          { st = DIStateExpIdle;  sz = CGSizeMake(ew, 70); }
    } else if ([self _swActive]) {
        st = DIStateSW; sz = CGSizeMake(kCompactW, kH);
    } else if ([self _musicActive]) {
        st = DIStateMusic; sz = CGSizeMake(kCompactW, kH);
    } else {
        st = DIStateIdle; sz = CGSizeMake(kIdleW, kH);
    }
    BOOL bubble = (st == DIStateSW && [self _musicActive]);
    CGFloat total = sz.width + (bubble ? kGap + kH : 0);
    CGFloat x = round((sw - total) / 2.0);
    CGRect wf = CGRectMake(x, kTop, sz.width, sz.height);
    CGFloat radius = (sz.height <= kH + 0.5) ? sz.height / 2.0 : MIN(36.0, sz.height / 2.0);

    BOOL grew = (sz.width > _window.frame.size.width + 1 || sz.height > _window.frame.size.height + 1);
    _state = st;

    void (^work)(void) = ^{
        self->_window.frame = wf;
        self->_window.rootViewController.view.frame = (CGRect){CGPointZero, sz};
        self->_pill.frame = (CGRect){CGPointZero, sz};
        [self->_pill layoutForState:st size:sz];
    };
    if (animated) {
        [UIView animateWithDuration:(grew ? 0.62 : 0.5) delay:0
             usingSpringWithDamping:(grew ? 0.72 : 0.86) initialSpringVelocity:0
                            options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionAllowUserInteraction
                         animations:work completion:nil];
        [_pill animateCornerRadius:radius];
    } else {
        work();
        _pill.layer.cornerRadius = radius;
    }

    // split island: secondary bubble
    CGRect shown = CGRectMake(x + sz.width + kGap, kTop, kH, kH);
    CGRect tucked = CGRectMake(x + sz.width - kH, kTop, kH, kH);
    [_bubble.eq setPlaying:bubble];
    _bubble.eq.color = _mColor ?: [UIColor whiteColor];
    if (bubble != _bubbleShown || bubble) {
        if (bubble && !_bubbleShown) _bubbleWindow.frame = tucked;
        void (^bw)(void) = ^{
            self->_bubbleWindow.frame = bubble ? shown : tucked;
            self->_bubbleWindow.alpha = bubble ? 1 : 0;
            self->_bubbleWindow.rootViewController.view.frame = CGRectMake(0, 0, kH, kH);
            self->_bubble.frame = CGRectMake(0, 0, kH, kH);
        };
        if (animated) {
            [UIView animateWithDuration:0.6 delay:(bubble && !_bubbleShown ? 0.08 : 0)
                 usingSpringWithDamping:0.7 initialSpringVelocity:0
                                options:UIViewAnimationOptionBeginFromCurrentState animations:bw completion:nil];
        } else {
            bw();
        }
        _bubbleShown = bubble;
    }
    [self _resetTicker];
}

// ---- banners (temporary) ----------------------------------------------------

- (void)_showBanner:(DIBanner *)b {
    if (!_window) return;
    _banner = b;
    [_pill configureBanner:b];
    [_bannerTimer invalidate];
    _bannerTimer = [NSTimer timerWithTimeInterval:(b.duration > 0 ? b.duration : 2.5) target:self
                                         selector:@selector(_bannerDone) userInfo:nil repeats:NO];
    [[NSRunLoop mainRunLoop] addTimer:_bannerTimer forMode:NSRunLoopCommonModes];
    [self _render:YES];
    [_pill pulse];
    if (b.unlock) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.3 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [self->_pill.bannerIcon setLockOpen:YES animated:YES];
        });
    }
}

- (void)_bannerDone {
    _banner = nil;
    [self _render:YES];
}

// ---- expanded -----------------------------------------------------------------

- (void)_setExpanded:(BOOL)e {
    _expanded = e;
    [_expandTimer invalidate];
    if (e) {
        [self _refreshBattery];
        _expandTimer = [NSTimer timerWithTimeInterval:([self _musicActive] ? 8.0 : 5.0) target:self
                                             selector:@selector(_autoCollapse) userInfo:nil repeats:NO];
        [[NSRunLoop mainRunLoop] addTimer:_expandTimer forMode:NSRunLoopCommonModes];
    }
    [self _render:YES];
}

- (void)_autoCollapse { [self _setExpanded:NO]; }

- (void)_tap:(UITapGestureRecognizer *)g {
    if (_banner) { [self _bannerDone]; return; }
    [self _setExpanded:!_expanded];
}

- (void)_longPress:(UILongPressGestureRecognizer *)g {
    if (g.state != UIGestureRecognizerStateBegan) return;
    _glass = !_glass;
    [[NSUserDefaults standardUserDefaults] setBool:_glass forKey:@"DI10Glass"];
    [_pill setGlass:_glass animated:YES];
    [_bubble setGlass:_glass];
    _expanded = NO;
    DIBanner *b = [DIBanner new];
    b.width = 200; b.leftIcon = DIIconDot; b.leftIconColor = _glass ? DIBlue() : [UIColor whiteColor];
    b.leftText = _glass ? @"Style : Verre" : @"Style : Noir"; b.duration = 1.6;
    [self _showBanner:b];
}

- (void)_openClock {
    UIApplication *app = [UIApplication sharedApplication];
    if ([app respondsToSelector:@selector(launchApplicationWithIdentifier:suspended:)]) {
        [app launchApplicationWithIdentifier:@"com.apple.mobiletimer" suspended:NO];
    }
    [self _setExpanded:NO];
}

- (void)_prev      { if (MRSend) MRSend(kMRPreviousTrack, NULL);   [self _bumpExpandTimer]; }
- (void)_next      { if (MRSend) MRSend(kMRNextTrack, NULL);       [self _bumpExpandTimer]; }
- (void)_playPause { if (MRSend) MRSend(kMRTogglePlayPause, NULL); [self _bumpExpandTimer]; }
- (void)_bumpExpandTimer {
    if (!_expanded) return;
    [_expandTimer invalidate];
    _expandTimer = [NSTimer timerWithTimeInterval:8.0 target:self selector:@selector(_autoCollapse)
                                         userInfo:nil repeats:NO];
    [[NSRunLoop mainRunLoop] addTimer:_expandTimer forMode:NSRunLoopCommonModes];
}

// ---- stopwatch ------------------------------------------------------------------

- (void)_setupStopwatch {
    int token = -1;
    notify_register_dispatch(kSWNotify, &token, dispatch_get_main_queue(), ^(int t) {
        uint64_t st = 0;
        notify_get_state(t, &st);
        DILog(@"chrono recu: mode=%d val=%llu", (int)(st & 3), st >> 2);
        [self _applyStopwatch:st];
    });
    uint64_t cur = 0;
    notify_get_state(token, &cur);
    if ((cur & 3) != DISWNone) [self _applyStopwatch:cur];   // resume after respring
}

- (void)_applyStopwatch:(uint64_t)st {
    int mode = (int)(st & 3);
    BOOL started = (_swMode == DISWNone && mode != DISWNone);
    _swMode = mode;
    _swVal = st >> 2;
    [self _updateStopwatchLabels];
    [self _render:YES];
    if (started && !_banner) [_pill pulse];
}

- (double)_swSeconds {
    if (_swMode == DISWRunning) return (DINowEpoch() * 1000.0 - (double)_swVal) / 1000.0;
    return (double)_swVal / 1000.0;
}

- (void)_updateStopwatchLabels {
    if (_swMode == DISWNone) return;
    double s = [self _swSeconds];
    [_pill setStopwatchCompact:DIFormatSW(s, NO) full:DIFormatSW(s, YES) running:(_swMode == DISWRunning)];
}

- (void)_resetTicker {
    [_ticker invalidate];
    _ticker = nil;
    if (_swMode != DISWRunning) return;
    NSTimeInterval iv = (_state == DIStateExpSW) ? 0.05 : 0.5;
    _ticker = [NSTimer timerWithTimeInterval:iv target:self selector:@selector(_updateStopwatchLabels)
                                    userInfo:nil repeats:YES];
    [[NSRunLoop mainRunLoop] addTimer:_ticker forMode:NSRunLoopCommonModes];
}

// ---- music (MediaRemote) -------------------------------------------------------

- (void)_setupMusic {
    DIMRLoad();
    if (MRRegister) MRRegister(dispatch_get_main_queue());
    NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
    for (NSString *n in @[@"kMRMediaRemoteNowPlayingInfoDidChangeNotification",
                          @"kMRMediaRemoteNowPlayingApplicationIsPlayingDidChangeNotification",
                          @"kMRMediaRemoteNowPlayingApplicationDidChangeNotification"]) {
        [nc addObserver:self selector:@selector(_refreshMusic) name:n object:nil];
    }
    [self _refreshMusic];
}

- (void)_refreshMusic {
    if (!MRGetInfo) return;
    MRGetInfo(dispatch_get_main_queue(), ^(CFDictionaryRef info) {
        NSDictionary *d = (__bridge NSDictionary *)info;
        NSString *title = [d[kMRTitle] isKindOfClass:[NSString class]] ? d[kMRTitle] : nil;
        NSString *artist = [d[kMRArtist] isKindOfClass:[NSString class]] ? d[kMRArtist] : nil;
        NSData *art = [d[kMRArtwork] isKindOfClass:[NSData class]] ? d[kMRArtwork] : nil;
        double rate = [d[kMRRate] respondsToSelector:@selector(doubleValue)] ? [d[kMRRate] doubleValue] : 0;
        void (^apply)(BOOL) = ^(BOOL playing) {
            [self _applyMusicTitle:title artist:artist art:art playing:(playing && d.count > 0)];
        };
        if (MRIsPlaying) MRIsPlaying(dispatch_get_main_queue(), ^(Boolean p) { apply(p || rate > 0); });
        else apply(rate > 0);
    });
}

- (void)_applyMusicTitle:(NSString *)title artist:(NSString *)artist art:(NSData *)art playing:(BOOL)playing {
    NSUInteger hash = art.length ? (art.length ^ [art hash]) : 0;
    if (hash != _mArtHash) {
        _mArtHash = hash;
        _mArt = art.length ? [UIImage imageWithData:art] : nil;
        _mColor = DIArtworkColor(_mArt);
    }
    BOOL newTrack = (title && ![title isEqualToString:_mTitle ?: @""]);
    BOOL started = (playing && !_mPlaying);
    _mTitle = title; _mArtist = artist; _mPlaying = playing;
    [_pill setMusicTitle:title artist:artist artwork:_mArt color:_mColor playing:playing];
    if (!_window) return;
    if (_state == DIStateExpMusic && !playing) {
        [_pill setMusicTitle:title artist:artist artwork:_mArt color:_mColor playing:NO];
        return;   // keep the expanded player open while paused
    }
    [self _render:YES];
    if ((started || (newTrack && playing)) && !_banner && _ready) [_pill pulse];
}

// ---- battery -------------------------------------------------------------------

- (void)_setupBattery {
    UIDevice *dev = [UIDevice currentDevice];
    dev.batteryMonitoringEnabled = YES;
    NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
    [nc addObserverForName:UIDeviceBatteryStateDidChangeNotification object:nil
                     queue:[NSOperationQueue mainQueue] usingBlock:^(NSNotification *n) {
        UIDeviceBatteryState st = [UIDevice currentDevice].batteryState;
        [self _refreshBattery];
        if (st == UIDeviceBatteryStateCharging && self->_ready) {
            float lv = [UIDevice currentDevice].batteryLevel;
            DIBanner *b = [DIBanner new];
            b.width = 236; b.leftIcon = DIIconBolt; b.leftIconColor = DIGreen();
            b.leftText = @"En charge";
            b.rightText = lv < 0 ? @"" : [NSString stringWithFormat:@"%d %%", (int)roundf(lv * 100)];
            b.rightTextColor = DIGreen(); b.rightIcon = DIIconBattery; b.rightIconColor = DIGreen();
            b.level = lv < 0 ? 1 : lv; b.duration = 3.0;
            self->_lowWarned = NO;
            [self _showBanner:b];
        }
    }];
    [nc addObserverForName:UIDeviceBatteryLevelDidChangeNotification object:nil
                     queue:[NSOperationQueue mainQueue] usingBlock:^(NSNotification *n) {
        [self _refreshBattery];
        UIDevice *d = [UIDevice currentDevice];
        float lv = d.batteryLevel;
        BOOL onBattery = (d.batteryState == UIDeviceBatteryStateUnplugged);
        if (onBattery && lv >= 0 && lv <= 0.2f && !self->_lowWarned && self->_ready) {
            self->_lowWarned = YES;
            DIBanner *b = [DIBanner new];
            b.width = 250; b.leftText = @"Batterie faible"; b.leftTextColor = DIRed();
            b.rightText = [NSString stringWithFormat:@"%d %%", (int)roundf(lv * 100)];
            b.rightTextColor = DIRed(); b.rightIcon = DIIconBattery; b.rightIconColor = DIRed();
            b.level = lv; b.duration = 3.5;
            [self _showBanner:b];
        }
        if (lv > 0.25f) self->_lowWarned = NO;
    }];
}

- (void)_refreshBattery {
    UIDevice *d = [UIDevice currentDevice];
    BOOL charging = (d.batteryState == UIDeviceBatteryStateCharging || d.batteryState == UIDeviceBatteryStateFull);
    [_pill setBatteryLevel:d.batteryLevel charging:charging];
}

// ---- ring/silent switch & unlock -------------------------------------------------

- (void)_setupSystemNotifications {
    int rt = -1;
    notify_register_dispatch("com.apple.springboard.ringerstate", &rt, dispatch_get_main_queue(), ^(int t) {
        uint64_t s = 0;
        notify_get_state(t, &s);
        DILog(@"ringer state=%llu", s);
        if (!self->_ready) return;
        BOOL silent = (s == 0);
        DIBanner *b = [DIBanner new];
        b.width = 210;
        b.leftIcon = silent ? DIIconBellSlash : DIIconBell;
        b.leftIconColor = silent ? DIRed() : [UIColor whiteColor];
        b.rightText = silent ? @"Silencieux" : @"Sonnerie";
        b.rightTextColor = silent ? DIRed() : [UIColor whiteColor];
        b.duration = 1.8;
        [self _showBanner:b];
    });

    int lt = -1;
    notify_register_dispatch("com.apple.springboard.lockstate", &lt, dispatch_get_main_queue(), ^(int t) {
        uint64_t s = 0;
        notify_get_state(t, &s);
        uint64_t prev = self->_lockState;
        self->_lockState = s;
        if (s == 0 && prev != 0 && self->_ready) {
            DIBanner *b = [DIBanner new];
            b.width = 140; b.leftIcon = DIIconLock; b.leftIconColor = [UIColor whiteColor];
            b.unlock = YES; b.duration = 1.3;
            [self _showBanner:b];
        }
        if (s != 0 && self->_expanded) [self _setExpanded:NO];
    });
    notify_get_state(lt, &_lockState);
}
@end

static void DIScheduleSetup(NSString *from) {
    DILog(@"schedule setup (from %@)", from);
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        @try {
            [[DIController shared] setup];
        } @catch (NSException *e) {
            DILog(@"setup FAILED: %@ - %@", e.name, e.reason);
        }
    });
}

// =============================================================================
#pragma mark - Clock app (com.apple.mobiletimer) : stopwatch watcher

static __weak UILabel   *gMTMain;            // the big stopwatch readout
static CGFloat           gMTMainSize = 0;
static double            gMTValue = -1;      // seconds shown
static double            gMTChangedEpoch = 0;
static BOOL              gMTBackground = NO;
static int               gMTPostedMode = -1;
static uint64_t          gMTPostedVal = 0;
static int               gMTToken = -1;
static dispatch_source_t gMTTimer;

// "00:05,12" / "00:05.12" / "1:02:03,45"  (the only Clock screen with hundredths)
static double DIParseSW(NSString *s) {
    if (s.length < 7 || s.length > 12) return -1;
    static NSRegularExpression *re;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        re = [NSRegularExpression regularExpressionWithPattern:
              @"^(?:(\\d{1,2}):)?(\\d{1,2}):(\\d{2})[.,](\\d{2})$" options:0 error:nil];
    });
    NSTextCheckingResult *m = [re firstMatchInString:s options:0 range:NSMakeRange(0, s.length)];
    if (!m) return -1;
    double h = 0;
    NSRange r1 = [m rangeAtIndex:1];
    if (r1.location != NSNotFound) h = [[s substringWithRange:r1] doubleValue];
    double mi = [[s substringWithRange:[m rangeAtIndex:2]] doubleValue];
    double se = [[s substringWithRange:[m rangeAtIndex:3]] doubleValue];
    double cs = [[s substringWithRange:[m rangeAtIndex:4]] doubleValue];
    return h * 3600.0 + mi * 60.0 + se + cs / 100.0;
}

static void DIMTPost(int mode, uint64_t val) {
    if (gMTToken < 0) notify_register_check(kSWNotify, &gMTToken);
    uint32_t r1 = notify_set_state(gMTToken, DIEncode(mode, val));
    uint32_t r2 = notify_post(kSWNotify);
    gMTPostedMode = mode;
    gMTPostedVal = val;
    DILog(@"MT -> chrono mode=%d val=%llu (set=%u post=%u)", mode, val, r1, r2);
}

static void DIMTEvaluate(void) {
    UILabel *l = gMTMain;
    if (!l || !l.window || gMTValue < 0) return;   // stopwatch not on screen: keep state
    BOOL running = (DINowEpoch() - gMTChangedEpoch) < 0.35;
    int mode; uint64_t val;
    if (gMTValue < 0.005)  { mode = DISWNone;    val = 0; }
    else if (running)      { mode = DISWRunning; val = (uint64_t)((gMTChangedEpoch - gMTValue) * 1000.0); }
    else                   { mode = DISWPaused;  val = (uint64_t)(gMTValue * 1000.0); }

    uint64_t diff = (val > gMTPostedVal) ? val - gMTPostedVal : gMTPostedVal - val;
    BOOL changed = (mode != gMTPostedMode)
                || (mode == DISWPaused  && diff > 0)
                || (mode == DISWRunning && diff > 500);
    if (changed) DIMTPost(mode, val);
}

static void DIMTSaw(UILabel *l, NSString *t) {
    double v = DIParseSW(t);
    if (v < 0) return;
    CGFloat sz = l.font.pointSize;
    if (!gMTMain || sz > gMTMainSize + 0.5) {
        gMTMain = l;
        gMTMainSize = sz;
        DILog(@"MT stopwatch readout found (size %.0f)", sz);
    }
    if (l != gMTMain) return;
    if (v != gMTValue) {
        gMTValue = v;
        gMTChangedEpoch = DINowEpoch();
    }
}

static void DIMTStart(void) {
    gMTTimer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, dispatch_get_main_queue());
    dispatch_source_set_timer(gMTTimer, dispatch_time(DISPATCH_TIME_NOW, 0), 250 * NSEC_PER_MSEC, 50 * NSEC_PER_MSEC);
    dispatch_source_set_event_handler(gMTTimer, ^{
        if (!gMTBackground) DIMTEvaluate();
    });
    dispatch_resume(gMTTimer);

    NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
    [nc addObserverForName:UIApplicationWillResignActiveNotification object:nil
                     queue:[NSOperationQueue mainQueue] usingBlock:^(NSNotification *n) {
        DIMTEvaluate();            // freeze the state when leaving the app
        gMTBackground = YES;
    }];
    [nc addObserverForName:UIApplicationDidBecomeActiveNotification object:nil
                     queue:[NSOperationQueue mainQueue] usingBlock:^(NSNotification *n) {
        gMTBackground = NO;
    }];
}

// =============================================================================
#pragma mark - Hooks

%group SB
%hook SpringBoard
- (void)applicationDidFinishLaunching:(id)application {
    %orig;
    DIScheduleSetup(@"applicationDidFinishLaunching");
}
%end
%end

%group MT
%hook UILabel
- (void)setText:(NSString *)text {
    %orig;
    DIMTSaw(self, text);
}
- (void)setAttributedText:(NSAttributedString *)text {
    %orig;
    DIMTSaw(self, text.string);
}
%end
%end

%ctor {
    NSString *bid = [[NSBundle mainBundle] bundleIdentifier];
    DILog(@"v2.0 loaded into %@", bid);
    if ([bid isEqualToString:@"com.apple.springboard"]) {
        %init(SB);
        [[NSNotificationCenter defaultCenter]
            addObserverForName:UIApplicationDidFinishLaunchingNotification object:nil
                         queue:[NSOperationQueue mainQueue] usingBlock:^(NSNotification *n) {
            DIScheduleSetup(@"didFinishLaunchingNotification");
        }];
    } else if ([bid isEqualToString:@"com.apple.mobiletimer"]) {
        %init(MT);
        DIMTStart();
    }
}
