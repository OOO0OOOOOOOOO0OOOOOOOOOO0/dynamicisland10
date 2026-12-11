// Gestes modernes 2 — shared declarations.
#import <UIKit/UIKit.h>

#define MGLog(fmt, ...) NSLog(@"[Gestes] " fmt, ##__VA_ARGS__)

// ---- glyphs (original vector drawings) -------------------------------------------
void MGDrawGlyph(NSString *name, CGRect rect, UIColor *color);

@interface MGGlyphView : UIView
@property (nonatomic, copy) NSString *glyph;
@property (nonatomic, strong) UIColor *color;
- (instancetype)initWithGlyph:(NSString *)glyph;
@end

// ---- system settings ------------------------------------------------------------
typedef NS_ENUM(NSInteger, MGToggle) {
    MGToggleAirplane, MGToggleCellular, MGToggleWiFi, MGToggleBluetooth,
    MGToggleRotationLock, MGToggleLowPower, MGToggleDND, MGToggleFlashlight, MGToggleNightShift
};
void MGBackendsInit(void);
BOOL MGToggleGet(MGToggle t);
void MGToggleSet(MGToggle t, BOOL on);
float MGBrightnessGet(void);
void MGBrightnessSet(float v);
float MGVolumeGet(void);
void MGVolumeSet(float v);
void MGLaunch(NSString *bundleID);
void MGMediaCommand(int command);   // 2 play/pause, 4 next, 5 previous
void MGNowPlaying(void (^done)(NSString *title, NSString *artist, UIImage *art, BOOL playing));
int MGBatteryPercent(void);

// ---- big lock-screen clock (date above time) -------------------------------------
@interface MGClockView : UIView
+ (CGFloat)preferredHeight;
@end

// ---- Control Center -------------------------------------------------------------
@interface MGControlCenter : NSObject
+ (instancetype)shared;
@property (nonatomic, readonly) BOOL visible;
- (void)handlePresentationPan:(UIPanGestureRecognizer *)g;
- (void)dismissAnimated:(BOOL)animated;
@end
