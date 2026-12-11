// =============================================================================
//  Batterie % — battery percentage inside the status bar battery icon (iOS 10).
//
//  UIStatusBarBatteryItemView draws the battery in every app (and SpringBoard).
//  Its -contentsImage is replaced by an original drawing in the recent iOS style:
//  rounded body, level fill, the number inside (cut out of the fill).
//    green  = charging / charged     yellow = Low Power Mode
//    red    = 20 % and below          else  = status bar color
//  Logs: "[Batt%]" in syslog.
// =============================================================================

#import <UIKit/UIKit.h>

#define BPLog(fmt, ...) NSLog(@"[Batt%%] " fmt, ##__VA_ARGS__)

@interface UIStatusBarForegroundStyleAttributes : NSObject
- (UIColor *)tintColor;
@end
@interface UIStatusBarItemView : UIView
- (UIStatusBarForegroundStyleAttributes *)foregroundStyle;
@end
@interface UIStatusBarBatteryItemView : UIStatusBarItemView
@end
@interface _UILegibilityImageSet : NSObject
+ (instancetype)imageFromImage:(UIImage *)image withShadowImage:(UIImage *)shadow;
- (UIImage *)image;
@end

static id BPIvar(id o, NSString *k) {
    @try { return [o valueForKey:k]; } @catch (NSException *e) { return nil; }
}

static UIImage *BPDraw(int cap, int state, BOOL saver, UIColor *tint, CGFloat height, CGFloat scale) {
    const CGFloat bodyW = 25.0, bodyH = 12.0, nubW = 1.6, gap = 1.2;
    CGSize size = CGSizeMake(bodyW + gap + nubW + 1.0, MAX(height, bodyH + 2));
    UIGraphicsBeginImageContextWithOptions(size, NO, scale);
    CGContextRef ctx = UIGraphicsGetCurrentContext();

    CGRect body = CGRectMake(0.5, round((size.height - bodyH) / 2 * 2) / 2, bodyW, bodyH);
    UIBezierPath *bodyPath = [UIBezierPath bezierPathWithRoundedRect:body cornerRadius:3.6];
    BOOL charging = (state == 1 || state == 2);
    UIColor *fillColor = tint;
    if (charging) fillColor = [UIColor colorWithRed:0.20 green:0.78 blue:0.35 alpha:1];
    else if (saver) fillColor = [UIColor colorWithRed:1.0 green:0.80 blue:0.0 alpha:1];
    else if (cap <= 20) fillColor = [UIColor colorWithRed:1.0 green:0.23 blue:0.19 alpha:1];

    // body background + nub
    [[tint colorWithAlphaComponent:0.35] setFill];
    [bodyPath fill];
    CGRect nub = CGRectMake(CGRectGetMaxX(body) + gap, CGRectGetMidY(body) - 2.2, nubW, 4.4);
    [[UIBezierPath bezierPathWithRoundedRect:nub byRoundingCorners:UIRectCornerTopRight | UIRectCornerBottomRight
                                 cornerRadii:CGSizeMake(1.2, 1.2)] fill];

    // level fill
    CGFloat level = MAX(0, MIN(100, cap)) / 100.0;
    CGRect fill = body;
    fill.size.width = round(body.size.width * level * 2) / 2;
    CGContextSaveGState(ctx);
    [bodyPath addClip];
    [fillColor setFill];
    UIRectFill(fill);
    CGContextRestoreGState(ctx);

    // number: drawn in the bar color over the empty part, cut out of the fill
    NSString *text = [NSString stringWithFormat:@"%d", MAX(0, MIN(100, cap))];
    UIFont *font = [UIFont systemFontOfSize:(cap >= 100 ? 8.6 : 9.6) weight:UIFontWeightBold];
    NSDictionary *attrs = @{NSFontAttributeName: font, NSForegroundColorAttributeName: tint};
    CGSize ts = [text sizeWithAttributes:attrs];
    CGPoint tp = CGPointMake(CGRectGetMidX(body) - ts.width / 2, CGRectGetMidY(body) - ts.height / 2);
    CGContextSaveGState(ctx);
    CGContextClipToRect(ctx, CGRectMake(CGRectGetMaxX(fill), 0, size.width, size.height));
    [text drawAtPoint:tp withAttributes:attrs];
    CGContextRestoreGState(ctx);
    CGContextSaveGState(ctx);
    CGContextClipToRect(ctx, fill);
    CGContextSetBlendMode(ctx, kCGBlendModeDestinationOut);
    [text drawAtPoint:tp withAttributes:@{NSFontAttributeName: font, NSForegroundColorAttributeName: [UIColor blackColor]}];
    CGContextRestoreGState(ctx);

    UIImage *img = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return img;
}

%hook UIStatusBarBatteryItemView
- (id)contentsImage {
    id orig = %orig;
    @try {
        Class setClass = NSClassFromString(@"_UILegibilityImageSet");
        UIImage *base = [orig respondsToSelector:@selector(image)] ? [(_UILegibilityImageSet *)orig image] : nil;
        if (!setClass || !base) return orig;
        int cap = [BPIvar(self, @"_capacity") intValue];
        int state = [BPIvar(self, @"_state") intValue];
        BOOL saver = [BPIvar(self, @"_batterySaverModeActive") boolValue];
        UIColor *tint = nil;
        UIStatusBarForegroundStyleAttributes *fs = [self respondsToSelector:@selector(foregroundStyle)] ? [self foregroundStyle] : nil;
        if ([fs respondsToSelector:@selector(tintColor)]) tint = [fs tintColor];
        if (!tint) tint = [UIColor whiteColor];
        UIImage *img = BPDraw(cap, state, saver, tint, base.size.height, base.scale ?: [UIScreen mainScreen].scale);
        id set = [setClass imageFromImage:img withShadowImage:nil];
        return set ?: orig;
    } @catch (NSException *e) {
        BPLog(@"draw failed: %@", e.reason);
        return orig;
    }
}
%end

%ctor {
    %init;
}
