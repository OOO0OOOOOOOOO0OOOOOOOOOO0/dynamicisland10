// =============================================================================
//  Glass Dock & Folders — floating glass dock and frosted folders for iOS 10.
//
//  * Dock (SBDockView): the blurred background becomes a floating, rounded
//    glass slab with a light rim and a top highlight; icon labels are hidden.
//  * Open folder (SBFolderBackgroundView): rounder corners + glass rim/highlight.
//  * Folder icons (SBFolderIconBackgroundView): glass rim.
//
//  Ivar names follow SpringBoard's long-stable layout (_backgroundView,
//  _labelView…). Every access is guarded: a missing name only disables that part.
//  Logs: "[GlassDock]" in syslog.
// =============================================================================

#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>

#define GDLog(fmt, ...) NSLog(@"[GlassDock] " fmt, ##__VA_ARGS__)

static const CGFloat kDockSide   = 8.0;     // side margin of the floating dock
static const CGFloat kDockTop    = 3.0;
static const CGFloat kDockHeight = 76.0;    // icons only, no labels
static const CGFloat kDockRadius = 26.0;
static char kRimKey;

static id GDIvar(id obj, NSString *key) {
    @try { return [obj valueForKey:key]; } @catch (NSException *e) { return nil; }
}

// ---- glass rim: thin light border + soft top highlight --------------------------

@interface GDRimView : UIView
@end
@implementation GDRimView {
    CAGradientLayer *_shine;
}
- (instancetype)initWithFrame:(CGRect)f {
    if ((self = [super initWithFrame:f])) {
        self.userInteractionEnabled = NO;
        self.backgroundColor = [UIColor colorWithWhite:1 alpha:0.06];
        self.layer.borderWidth = 0.75;
        self.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.32].CGColor;
        self.layer.masksToBounds = YES;
        _shine = [CAGradientLayer layer];
        _shine.colors = @[(id)[UIColor colorWithWhite:1 alpha:0.22].CGColor,
                          (id)[UIColor colorWithWhite:1 alpha:0.0].CGColor];
        _shine.startPoint = CGPointMake(0.5, 0);
        _shine.endPoint = CGPointMake(0.5, 0.55);
        [self.layer addSublayer:_shine];
    }
    return self;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    _shine.frame = self.bounds;
    [CATransaction commit];
}
@end

static GDRimView *GDRim(UIView *host) {
    GDRimView *rim = objc_getAssociatedObject(host, &kRimKey);
    if (!rim) {
        rim = [[GDRimView alloc] initWithFrame:host.bounds];
        objc_setAssociatedObject(host, &kRimKey, rim, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return rim;
}

static void GDRound(UIView *v, CGRect frame, CGFloat radius) {
    if (!v) return;
    v.frame = frame;
    v.layer.cornerRadius = radius;
    v.layer.masksToBounds = YES;
}

// =============================================================================
#pragma mark - Dock

static void GDStyleDock(UIView *dock) {
    @try {
        CGRect b = dock.bounds;
        CGFloat h = MIN(kDockHeight, b.size.height - kDockTop - 6);
        CGRect slab = CGRectMake(kDockSide, kDockTop, b.size.width - 2 * kDockSide, h);

        UIView *bg = GDIvar(dock, @"_backgroundView");          // SBWallpaperEffectView (blur)
        UIView *bgImage = GDIvar(dock, @"_backgroundImageView"); // reduce-transparency fallback
        UIView *a11y = GDIvar(dock, @"_accessibilityBackgroundView");
        GDRound(bg, slab, kDockRadius);
        GDRound(bgImage, slab, kDockRadius);
        GDRound(a11y, slab, kDockRadius);

        GDRimView *rim = GDRim(dock);
        rim.layer.cornerRadius = kDockRadius;
        rim.frame = slab;
        UIView *above = bgImage.superview == dock ? bgImage : (bg.superview == dock ? bg : nil);
        if (rim.superview != dock) {
            if (above) [dock insertSubview:rim aboveSubview:above];
            else [dock insertSubview:rim atIndex:0];
        }
    } @catch (NSException *e) {
        GDLog(@"dock failed: %@", e.reason);
    }
}

%hook SBDockView
- (void)layoutSubviews {
    %orig;
    GDStyleDock((UIView *)self);
}
%end

// ---- no labels under dock icons --------------------------------------------------

static BOOL GDInDock(UIView *v) {
    for (UIView *p = v.superview; p; p = p.superview) {
        NSString *n = NSStringFromClass([p class]);
        if ([n rangeOfString:@"Dock"].location != NSNotFound) return YES;
        if ([n rangeOfString:@"Folder"].location != NSNotFound) return NO;
        if ([p isKindOfClass:[UIWindow class]]) return NO;
    }
    return NO;
}

%hook SBIconView
- (void)layoutSubviews {
    %orig;
    @try {
        UIView *label = GDIvar(self, @"_labelView");
        if (label) label.hidden = GDInDock((UIView *)self);
    } @catch (NSException *e) {}
}
%end

// =============================================================================
#pragma mark - Folders

%hook SBFolderBackgroundView
- (void)layoutSubviews {
    %orig;
    @try {
        UIView *v = (UIView *)self;
        CGFloat r = MIN(44.0, v.bounds.size.width * 0.14);
        v.layer.cornerRadius = r;
        v.layer.masksToBounds = YES;
        UIView *backdrop = GDIvar(v, @"_backdropView");
        if (backdrop) { backdrop.layer.cornerRadius = r; backdrop.layer.masksToBounds = YES; }
        GDRimView *rim = GDRim(v);
        rim.layer.cornerRadius = r;
        rim.frame = v.bounds;
        if (rim.superview != v) [v addSubview:rim];
        else [v bringSubviewToFront:rim];
    } @catch (NSException *e) {
        GDLog(@"folder failed: %@", e.reason);
    }
}
%end

%hook SBFolderIconBackgroundView
- (void)layoutSubviews {
    %orig;
    @try {
        UIView *v = (UIView *)self;
        CGFloat r = round(v.bounds.size.width * 0.225);
        GDRimView *rim = GDRim(v);
        rim.backgroundColor = [UIColor colorWithWhite:1 alpha:0.04];
        rim.layer.cornerRadius = r;
        rim.frame = v.bounds;
        if (rim.superview != v) [v addSubview:rim];
    } @catch (NSException *e) {}
}
%end

%ctor {
    GDLog(@"loaded into %@", [[NSBundle mainBundle] bundleIdentifier]);
    %init;
}
