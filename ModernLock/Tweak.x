// =============================================================================
//  Lock Screen Moderne — modern lock screen for iOS 10 (SpringBoard).
//
//  * Clock: the stock SBFLockScreenDateView labels are hidden and replaced by a
//    big bold clock with the date above it (recent iOS layout). It follows the
//    stock view's alpha (swipes, Today view) and the wallpaper legibility color.
//  * Notifications: the lock screen list (NCNotificationPriorityListViewController)
//    is stacked from the bottom of the screen instead of hanging under the clock.
//
//  Class names come from the iOS 10 runtime headers. Everything is guarded:
//  a missing ivar or class only disables that part.
//  Logs: "[ModernLock]" in syslog.
// =============================================================================

#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>
#include <dlfcn.h>

#define MLLog(fmt, ...) NSLog(@"[ModernLock] " fmt, ##__VA_ARGS__)

@interface SBFLockScreenDateView : UIView
@property (nonatomic, retain) NSDate *date;
@property (nonatomic, retain) UIView *customSubtitleView;
@property (nonatomic, retain) UIColor *textColor;
- (id)_timeLabel;
@end

static const CGFloat kDateH = 24.0;
static const CGFloat kTimeH = 104.0;
static char kClockKey, kInsetKey;

// =============================================================================
#pragma mark - Clock view

@interface MLClockView : UIView
- (void)updateWithDate:(NSDate *)date color:(UIColor *)color;
@end

@implementation MLClockView {
    UILabel *_dateLabel, *_timeLabel;
    NSDateFormatter *_dateFmt, *_timeFmt;
}

- (instancetype)initWithFrame:(CGRect)f {
    if ((self = [super initWithFrame:f])) {
        self.userInteractionEnabled = NO;
        self.backgroundColor = [UIColor clearColor];
        _dateLabel = [UILabel new];
        _dateLabel.font = [UIFont systemFontOfSize:20 weight:UIFontWeightSemibold];
        _dateLabel.textAlignment = NSTextAlignmentCenter;
        _timeLabel = [UILabel new];
        _timeLabel.font = [UIFont systemFontOfSize:96 weight:UIFontWeightBold];
        _timeLabel.textAlignment = NSTextAlignmentCenter;
        _timeLabel.adjustsFontSizeToFitWidth = YES;
        _timeLabel.minimumScaleFactor = 0.6;
        for (UILabel *l in @[_dateLabel, _timeLabel]) {
            l.backgroundColor = [UIColor clearColor];
            l.layer.shadowColor = [UIColor blackColor].CGColor;
            l.layer.shadowOpacity = 0.18;
            l.layer.shadowRadius = 10;
            l.layer.shadowOffset = CGSizeMake(0, 1);
            [self addSubview:l];
        }
        _dateFmt = [NSDateFormatter new];
        _dateFmt.locale = [NSLocale currentLocale];
        [_dateFmt setLocalizedDateFormatFromTemplate:@"EEEEdMMMM"];
        _timeFmt = [NSDateFormatter new];
        _timeFmt.locale = [NSLocale currentLocale];
        [_timeFmt setLocalizedDateFormatFromTemplate:@"jmm"];
    }
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = self.bounds.size.width;
    _dateLabel.frame = CGRectMake(12, 0, w - 24, kDateH);
    _timeLabel.frame = CGRectMake(10, kDateH - 8, w - 20, kTimeH);
}

- (void)updateWithDate:(NSDate *)date color:(UIColor *)color {
    NSDate *d = date ?: [NSDate date];
    NSString *ds = [_dateFmt stringFromDate:d];
    if (ds.length) ds = [[[ds substringToIndex:1] uppercaseString] stringByAppendingString:[ds substringFromIndex:1]];
    // drop the AM/PM marker if the locale uses 12-hour time, like recent iOS
    NSString *ts = [_timeFmt stringFromDate:d];
    ts = [[ts stringByReplacingOccurrencesOfString:_timeFmt.AMSymbol ?: @"" withString:@""]
                stringByReplacingOccurrencesOfString:_timeFmt.PMSymbol ?: @"" withString:@""];
    ts = [ts stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
    _dateLabel.text = ds;
    _timeLabel.text = ts;
    UIColor *c = color ?: [UIColor whiteColor];
    _dateLabel.textColor = [c colorWithAlphaComponent:0.9];
    _timeLabel.textColor = c;
}
@end

// =============================================================================
#pragma mark - Helpers on the stock date view

static id MLIvar(id obj, NSString *key) {
    @try { return [obj valueForKey:key]; } @catch (NSException *e) { return nil; }
}

static UIView *MLStockTime(SBFLockScreenDateView *v) {
    if ([v respondsToSelector:@selector(_timeLabel)]) return [v _timeLabel];
    return MLIvar(v, @"_timeLabel");
}

static UIColor *MLColor(SBFLockScreenDateView *v) {
    UIColor *c = nil;
    @try {
        if ([v respondsToSelector:@selector(textColor)]) c = v.textColor;
        if (!c) {
            id ls = MLIvar(v, @"legibilitySettings");
            if ([ls respondsToSelector:@selector(primaryColor)]) c = [ls performSelector:@selector(primaryColor)];
        }
    } @catch (NSException *e) {}
    return c ?: [UIColor whiteColor];
}

static void MLSyncAlpha(SBFLockScreenDateView *v) {
    MLClockView *clock = objc_getAssociatedObject(v, &kClockKey);
    UIView *t = MLStockTime(v);
    if (clock && t) clock.alpha = t.alpha;
}

static void MLApply(SBFLockScreenDateView *v) {
    @try {
        MLClockView *clock = objc_getAssociatedObject(v, &kClockKey);
        if (!clock) {
            clock = [[MLClockView alloc] initWithFrame:CGRectZero];
            objc_setAssociatedObject(v, &kClockKey, clock, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            [v addSubview:clock];
            MLLog(@"clock installed");
        }
        v.clipsToBounds = NO;
        CGFloat w = v.bounds.size.width;
        clock.frame = CGRectMake(0, -10, w, kDateH + kTimeH);
        [v bringSubviewToFront:clock];

        UIView *stockTime = MLStockTime(v);
        UIView *stockDate = MLIvar(v, @"_dateSubtitleView");
        stockTime.hidden = YES;
        stockDate.hidden = YES;

        // custom subtitle (e.g. "charged 80%"): keep it, under the big clock
        UIView *custom = [v respondsToSelector:@selector(customSubtitleView)] ? v.customSubtitleView : nil;
        if (custom && custom.superview) {
            CGRect f = custom.frame;
            f.origin.y = CGRectGetMaxY(clock.frame) - 4;
            custom.frame = f;
        }
        [clock updateWithDate:([v respondsToSelector:@selector(date)] ? v.date : nil) color:MLColor(v)];
        MLSyncAlpha(v);
    } @catch (NSException *e) {
        MLLog(@"apply failed: %@", e.reason);
    }
}

%group Clock
%hook SBFLockScreenDateView
- (void)layoutSubviews {
    %orig;
    MLApply((SBFLockScreenDateView *)self);
}
- (void)setDate:(NSDate *)date {
    %orig;
    MLClockView *clock = objc_getAssociatedObject(self, &kClockKey);
    [clock updateWithDate:date color:MLColor((SBFLockScreenDateView *)self)];
}
- (void)_updateLabelAlpha {
    %orig;
    MLSyncAlpha((SBFLockScreenDateView *)self);
}
- (void)setContentAlpha:(double)alpha withSubtitleVisible:(BOOL)visible {
    %orig;
    MLSyncAlpha((SBFLockScreenDateView *)self);
}
- (void)setTextColor:(UIColor *)color {
    %orig;
    MLApply((SBFLockScreenDateView *)self);
}
%end
%end

// =============================================================================
#pragma mark - Notifications stacked at the bottom

static void MLStackBottom(UICollectionView *cv) {
    if (![cv isKindOfClass:[UICollectionView class]]) return;
    UIEdgeInsets in = cv.contentInset;
    NSArray *st = objc_getAssociatedObject(cv, &kInsetKey);       // @[appliedTop, baseTop]
    CGFloat base = in.top;
    if (st.count == 2 && fabs([st[0] doubleValue] - in.top) < 0.5) base = [st[1] doubleValue];
    CGFloat contentH = cv.contentSize.height;
    CGFloat extra = 0;
    if (contentH > 1) extra = MAX(0, cv.bounds.size.height - base - in.bottom - contentH - 10);
    CGFloat top = base + extra;
    if (fabs(top - in.top) < 0.5) return;
    BOOL atRest = !cv.isTracking && !cv.isDragging && !cv.isDecelerating && fabs(cv.contentOffset.y + in.top) < 1;
    in.top = top;
    objc_setAssociatedObject(cv, &kInsetKey, @[@(top), @(base)], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    cv.contentInset = in;
    if (atRest) cv.contentOffset = CGPointMake(cv.contentOffset.x, -top);
}

%group Notifs
%hook NCNotificationPriorityListViewController
- (void)viewDidLayoutSubviews {
    %orig;
    @try {
        UICollectionView *cv = [(UICollectionViewController *)self collectionView];
        MLStackBottom(cv);
    } @catch (NSException *e) {}
}
%end
%end

%ctor {
    MLLog(@"loaded into %@", [[NSBundle mainBundle] bundleIdentifier]);
    dlopen("/System/Library/PrivateFrameworks/SpringBoardFoundation.framework/SpringBoardFoundation", RTLD_LAZY);
    dlopen("/System/Library/PrivateFrameworks/UserNotificationsUIKit.framework/UserNotificationsUIKit", RTLD_LAZY);
    if (NSClassFromString(@"SBFLockScreenDateView")) %init(Clock);
    else MLLog(@"SBFLockScreenDateView not found");
    if (NSClassFromString(@"NCNotificationPriorityListViewController")) %init(Notifs);
    else MLLog(@"NCNotificationPriorityListViewController not found");
}
