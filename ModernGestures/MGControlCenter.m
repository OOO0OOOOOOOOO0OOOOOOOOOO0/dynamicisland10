// Gestes modernes 2 — a recent-iOS style Control Center, pulled down from the
// top-right corner. Original layout and drawings; every button drives the real
// system setting (see MGBackends.m).
#import "MG.h"
#import <QuartzCore/QuartzCore.h>

@interface UIWindow (MGSecure)
- (void)_setSecure:(BOOL)secure;
@end

static UIColor *Hex(unsigned hex) {
    return [UIColor colorWithRed:((hex >> 16) & 255) / 255.0 green:((hex >> 8) & 255) / 255.0 blue:(hex & 255) / 255.0 alpha:1];
}
static UIColor *Glass(void) { return [UIColor colorWithWhite:1 alpha:0.14]; }
static UIColor *GlassButton(void) { return [UIColor colorWithWhite:1 alpha:0.18]; }
static const NSInteger kModuleTag = 7700;

static void MGStyleGlass(UIView *v, CGFloat radius) {
    v.backgroundColor = Glass();
    v.layer.cornerRadius = radius;
    v.layer.borderWidth = 0.5;
    v.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.16].CGColor;
}

// =============================================================================
#pragma mark - Pressable base (shrinks while pressed)

@interface MGPressable : UIControl
@property (nonatomic, copy) void (^tapAction)(void);
@end
@implementation MGPressable
- (void)setHighlighted:(BOOL)h {
    [super setHighlighted:h];
    [UIView animateWithDuration:(h ? 0.12 : 0.35) delay:0 usingSpringWithDamping:0.6 initialSpringVelocity:0
                        options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionAllowUserInteraction
                     animations:^{ self.transform = h ? CGAffineTransformMakeScale(0.92, 0.92) : CGAffineTransformIdentity; }
                     completion:nil];
}
- (void)endTrackingWithTouch:(UITouch *)t withEvent:(UIEvent *)e {
    [super endTrackingWithTouch:t withEvent:e];
    if (t && CGRectContainsPoint(CGRectInset(self.bounds, -20, -20), [t locationInView:self]) && self.tapAction) self.tapAction();
}
@end

// =============================================================================
#pragma mark - Round toggle / launcher

@interface MGRoundButton : MGPressable
@property (nonatomic) BOOL on;
@property (nonatomic, strong) UIColor *onColor, *onGlyphColor;
@property (nonatomic, strong) MGGlyphView *glyphView;
@property (nonatomic) CGFloat glyphScale;
@end
@implementation MGRoundButton
- (instancetype)initWithGlyph:(NSString *)g {
    if ((self = [super initWithFrame:CGRectZero])) {
        _glyphScale = 0.46;
        _onColor = [UIColor whiteColor];
        _onGlyphColor = [UIColor whiteColor];
        _glyphView = [[MGGlyphView alloc] initWithGlyph:g];
        [self addSubview:_glyphView];
        self.layer.borderWidth = 0.5;
        [self _apply];
    }
    return self;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = self.bounds.size.width, s = round(w * _glyphScale);
    self.layer.cornerRadius = w / 2;
    _glyphView.frame = CGRectMake((w - s) / 2, (self.bounds.size.height - s) / 2, s, s);
}
- (void)setOn:(BOOL)on { _on = on; [self _apply]; }
- (void)_apply {
    self.backgroundColor = _on ? _onColor : GlassButton();
    self.layer.borderColor = (_on ? [UIColor clearColor] : [UIColor colorWithWhite:1 alpha:0.14]).CGColor;
    _glyphView.color = _on ? _onGlyphColor : [UIColor whiteColor];
}
@end

// =============================================================================
#pragma mark - Tall slider (brightness / volume)

@interface MGSlider : UIControl
@property (nonatomic) float value;
@property (nonatomic, copy) void (^changed)(float v);
- (instancetype)initWithGlyph:(NSString *)g;
@end
@implementation MGSlider {
    UIView *_fill, *_clip;
    MGGlyphView *_glyph, *_glyphDark;
    float _startValue;
    CGFloat _startY;
}
- (instancetype)initWithGlyph:(NSString *)g {
    if ((self = [super initWithFrame:CGRectZero])) {
        MGStyleGlass(self, 0);
        self.clipsToBounds = YES;
        _fill = [UIView new];
        _fill.backgroundColor = [UIColor whiteColor];
        _fill.userInteractionEnabled = NO;
        [self addSubview:_fill];
        _glyph = [[MGGlyphView alloc] initWithGlyph:g];
        [self addSubview:_glyph];
        _clip = [UIView new];
        _clip.clipsToBounds = YES;
        _clip.userInteractionEnabled = NO;
        _glyphDark = [[MGGlyphView alloc] initWithGlyph:g];
        _glyphDark.color = [UIColor colorWithWhite:0.32 alpha:1];
        [_clip addSubview:_glyphDark];
        [self addSubview:_clip];
    }
    return self;
}
- (void)setValue:(float)v { _value = MAX(0.0f, MIN(1.0f, v)); [self setNeedsLayout]; }
- (void)layoutSubviews {
    [super layoutSubviews];
    CGSize s = self.bounds.size;
    self.layer.cornerRadius = s.width * 0.42;
    CGFloat fh = round(s.height * _value);
    _fill.frame = CGRectMake(0, s.height - fh, s.width, fh);
    CGFloat g = round(s.width * 0.42);
    CGRect gr = CGRectMake((s.width - g) / 2, s.height - g - s.width * 0.3, g, g);
    _glyph.frame = gr;
    _clip.frame = _fill.frame;
    _glyphDark.frame = [self convertRect:gr toView:_clip];
}
- (BOOL)beginTrackingWithTouch:(UITouch *)t withEvent:(UIEvent *)e {
    _startValue = _value;
    _startY = [t locationInView:self].y;
    [UIView animateWithDuration:0.2 animations:^{ self.transform = CGAffineTransformMakeScale(1.05, 1.03); }];
    return YES;
}
- (BOOL)continueTrackingWithTouch:(UITouch *)t withEvent:(UIEvent *)e {
    CGFloat dy = _startY - [t locationInView:self].y;
    self.value = _startValue + dy / self.bounds.size.height;
    [self layoutIfNeeded];
    if (self.changed) self.changed(_value);
    return YES;
}
- (void)endTrackingWithTouch:(UITouch *)t withEvent:(UIEvent *)e { [self _release]; }
- (void)cancelTrackingWithEvent:(UIEvent *)e { [self _release]; }
- (void)_release {
    [UIView animateWithDuration:0.4 delay:0 usingSpringWithDamping:0.6 initialSpringVelocity:0 options:0
                     animations:^{ self.transform = CGAffineTransformIdentity; } completion:nil];
}
@end

// =============================================================================
#pragma mark - Wide toggle (Ne pas déranger)

@interface MGWideToggle : MGPressable
@property (nonatomic) BOOL on;
@end
@implementation MGWideToggle {
    UIView *_circle;
    MGGlyphView *_glyph;
    UILabel *_label;
}
- (instancetype)initWithGlyph:(NSString *)g title:(NSString *)title {
    if ((self = [super initWithFrame:CGRectZero])) {
        MGStyleGlass(self, 0);
        _circle = [UIView new];
        _circle.userInteractionEnabled = NO;
        [self addSubview:_circle];
        _glyph = [[MGGlyphView alloc] initWithGlyph:g];
        [_circle addSubview:_glyph];
        _label = [UILabel new];
        _label.text = title;
        _label.numberOfLines = 2;
        _label.textColor = [UIColor whiteColor];
        _label.font = [UIFont systemFontOfSize:13 weight:UIFontWeightSemibold];
        _label.adjustsFontSizeToFitWidth = YES;
        _label.minimumScaleFactor = 0.8;
        [self addSubview:_label];
        [self setOn:NO];
    }
    return self;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGSize s = self.bounds.size;
    self.layer.cornerRadius = s.height / 2;
    CGFloat c = s.height - 14;
    _circle.frame = CGRectMake(7, 7, c, c);
    _circle.layer.cornerRadius = c / 2;
    CGFloat g = round(c * 0.5);
    _glyph.frame = CGRectMake((c - g) / 2, (c - g) / 2, g, g);
    _label.frame = CGRectMake(c + 15, 0, s.width - c - 22, s.height);
}
- (void)setOn:(BOOL)on {
    _on = on;
    _circle.backgroundColor = on ? Hex(0x5E5CE6) : GlassButton();
}
@end

// =============================================================================
#pragma mark - Now Playing platter

@interface MGMediaPlatter : UIView
- (void)refresh;
@end
@implementation MGMediaPlatter {
    UIImageView *_art;
    UIView *_artPlaceholder;
    UILabel *_title, *_artist;
    MGRoundButton *_prev, *_play, *_next;
    BOOL _playing;
}
- (instancetype)initWithFrame:(CGRect)f {
    if ((self = [super initWithFrame:f])) {
        MGStyleGlass(self, 30);
        _artPlaceholder = [UIView new];
        _artPlaceholder.backgroundColor = [UIColor colorWithWhite:1 alpha:0.16];
        _artPlaceholder.layer.cornerRadius = 9;
        MGGlyphView *note = [[MGGlyphView alloc] initWithGlyph:@"note"];
        note.color = [UIColor colorWithWhite:1 alpha:0.75];
        note.frame = CGRectMake(10, 10, 20, 20);
        [_artPlaceholder addSubview:note];
        [self addSubview:_artPlaceholder];
        _art = [UIImageView new];
        _art.layer.cornerRadius = 9;
        _art.clipsToBounds = YES;
        _art.contentMode = UIViewContentModeScaleAspectFill;
        [self addSubview:_art];
        _title = [UILabel new];
        _title.font = [UIFont systemFontOfSize:14 weight:UIFontWeightSemibold];
        _title.textColor = [UIColor whiteColor];
        [self addSubview:_title];
        _artist = [UILabel new];
        _artist.font = [UIFont systemFontOfSize:12];
        _artist.textColor = [UIColor colorWithWhite:1 alpha:0.6];
        [self addSubview:_artist];
        __weak MGMediaPlatter *ws = self;
        _prev = [self _control:@"prev" command:5];
        _play = [self _control:@"play" command:2];
        _next = [self _control:@"next" command:4];
        _play.tapAction = ^{
            MGMediaCommand(2);
            MGMediaPlatter *s = ws;
            if (!s) return;
            s->_playing = !s->_playing;
            s->_play.glyphView.glyph = s->_playing ? @"pause" : @"play";
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ [ws refresh]; });
        };
    }
    return self;
}
- (MGRoundButton *)_control:(NSString *)glyph command:(int)cmd {
    MGRoundButton *b = [[MGRoundButton alloc] initWithGlyph:glyph];
    b.backgroundColor = [UIColor clearColor];
    b.layer.borderWidth = 0;
    b.glyphScale = 0.5;
    __weak MGMediaPlatter *ws = self;
    b.tapAction = ^{
        MGMediaCommand(cmd);
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.6 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ [ws refresh]; });
    };
    [self addSubview:b];
    return b;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGSize s = self.bounds.size;
    _art.frame = _artPlaceholder.frame = CGRectMake(14, 14, 40, 40);
    _title.frame = CGRectMake(14, 62, s.width - 28, 18);
    _artist.frame = CGRectMake(14, 80, s.width - 28, 16);
    CGFloat b = 32, y = s.height - b - 10, gap = (s.width - 3 * b) / 4;
    _prev.frame = CGRectMake(gap, y, b, b);
    _play.frame = CGRectMake(gap * 2 + b, y, b, b);
    _next.frame = CGRectMake(gap * 3 + b * 2, y, b, b);
    for (MGRoundButton *c in @[_prev, _play, _next]) { c.backgroundColor = [UIColor clearColor]; c.layer.borderWidth = 0; }
}
- (void)refresh {
    MGNowPlaying(^(NSString *title, NSString *artist, UIImage *art, BOOL playing) {
        self->_title.text = title.length ? title : @"Pas de lecture";
        self->_artist.text = artist ?: @"";
        self->_art.image = art;
        self->_art.hidden = (art == nil);
        self->_playing = playing;
        self->_play.glyphView.glyph = playing ? @"pause" : @"play";
    });
}
@end

// =============================================================================
#pragma mark - Root view controller (portrait)

@interface MGCCViewController : UIViewController
@end
@implementation MGCCViewController
- (BOOL)shouldAutorotate { return NO; }
- (UIInterfaceOrientationMask)supportedInterfaceOrientations { return UIInterfaceOrientationMaskPortrait; }
- (BOOL)prefersStatusBarHidden { return YES; }
@end

// =============================================================================
#pragma mark - Control Center

@interface MGControlCenter () <UIGestureRecognizerDelegate>
@end

@implementation MGControlCenter {
    UIWindow *_window;
    UIVisualEffectView *_blur;
    UIViewPropertyAnimator *_blurAnimator;
    UIView *_dim, *_content;
    NSMutableArray *_modules;
    NSMutableDictionary *_toggles;        // @(MGToggle) -> button
    MGSlider *_brightness, *_volume;
    MGWideToggle *_dnd;
    MGMediaPlatter *_media;
    UILabel *_battery;
    CADisplayLink *_link;
    CGFloat _progress, _velocity, _target;
    CFTimeInterval _lastTick;
    NSTimer *_refreshTimer;
    BOOL _visible;
}

+ (instancetype)shared {
    static MGControlCenter *c;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ c = [MGControlCenter new]; });
    return c;
}
- (BOOL)visible { return _visible; }

// ---- building ---------------------------------------------------------------------

- (void)_build {
    if (_window) return;
    MGBackendsInit();
    CGRect B = [UIScreen mainScreen].bounds;
    CGFloat W = B.size.width;
    _window = [[UIWindow alloc] initWithFrame:B];
    _window.windowLevel = 99000;
    _window.backgroundColor = [UIColor clearColor];
    MGCCViewController *vc = [MGCCViewController new];
    vc.view.frame = B;
    vc.view.backgroundColor = [UIColor clearColor];
    _window.rootViewController = vc;
    if ([_window respondsToSelector:@selector(_setSecure:)]) [_window _setSecure:YES];
    UIView *root = vc.view;

    _blur = [[UIVisualEffectView alloc] initWithEffect:nil];
    _blur.frame = B;
    [root addSubview:_blur];
    _dim = [[UIView alloc] initWithFrame:B];
    _dim.backgroundColor = [UIColor colorWithWhite:0 alpha:0.22];
    [root addSubview:_dim];
    _content = [[UIView alloc] initWithFrame:B];
    [root addSubview:_content];

    UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(_backgroundTap:)];
    tap.delegate = self;
    [root addGestureRecognizer:tap];
    UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(_dismissPan:)];
    pan.delegate = self;
    [root addGestureRecognizer:pan];

    // grid: 4 columns of square modules
    CGFloat g = round(W * 0.044), u = floor((W - W * 0.14 - 3 * g) / 4);
    CGFloat m = round((W - 4 * u - 3 * g) / 2), top = 46;
    CGFloat (^X)(int) = ^CGFloat(int i) { return m + i * (u + g); };
    CGFloat (^Y)(int) = ^CGFloat(int j) { return top + j * (u + g); };
    CGFloat span2 = 2 * u + g;
    _modules = [NSMutableArray array];
    _toggles = [NSMutableDictionary dictionary];

    // status row: battery
    _battery = [[UILabel alloc] initWithFrame:CGRectMake(W - m - 120, 14, 88, 20)];
    _battery.textAlignment = NSTextAlignmentRight;
    _battery.textColor = [UIColor whiteColor];
    _battery.font = [UIFont systemFontOfSize:13 weight:UIFontWeightSemibold];
    [_content addSubview:_battery];
    MGGlyphView *batt = [[MGGlyphView alloc] initWithGlyph:@"battery"];
    batt.frame = CGRectMake(W - m - 28, 12, 26, 24);
    [_content addSubview:batt];

    // connectivity platter
    UIView *conn = [[UIView alloc] initWithFrame:CGRectMake(X(0), Y(0), span2, span2)];
    MGStyleGlass(conn, 30);
    [self _addModule:conn];
    CGFloat q = span2 / 2, b = u - 6;
    NSArray *connDefs = @[@[@(MGToggleAirplane), @"airplane", Hex(0xFF9500)],
                          @[@(MGToggleCellular), @"antenna", Hex(0x34C759)],
                          @[@(MGToggleWiFi), @"wifi", Hex(0x0A84FF)],
                          @[@(MGToggleBluetooth), @"bluetooth", Hex(0x0A84FF)]];
    for (int i = 0; i < 4; i++) {
        MGRoundButton *btn = [self _toggleButton:(MGToggle)[connDefs[i][0] integerValue] glyph:connDefs[i][1]
                                         onColor:connDefs[i][2] glyphOn:[UIColor whiteColor]];
        btn.frame = CGRectMake((i % 2) * q + (q - b) / 2, (i / 2) * q + (q - b) / 2, b, b);
        [conn addSubview:btn];
    }

    // now playing
    _media = [[MGMediaPlatter alloc] initWithFrame:CGRectMake(X(2), Y(0), span2, span2)];
    [self _addModule:_media];

    // rotation lock, low power
    MGRoundButton *rot = [self _toggleButton:MGToggleRotationLock glyph:@"rotationlock" onColor:[UIColor whiteColor] glyphOn:Hex(0xFF3B30)];
    rot.frame = CGRectMake(X(0), Y(2), u, u);
    [self _addModule:rot];
    MGRoundButton *lp = [self _toggleButton:MGToggleLowPower glyph:@"battery" onColor:Hex(0xFFCC00) glyphOn:[UIColor blackColor]];
    lp.frame = CGRectMake(X(1), Y(2), u, u);
    [self _addModule:lp];

    // sliders
    _brightness = [[MGSlider alloc] initWithGlyph:@"sun"];
    _brightness.frame = CGRectMake(X(2), Y(2), u, span2);
    _brightness.changed = ^(float v) { MGBrightnessSet(v); };
    [self _addModule:_brightness];
    _volume = [[MGSlider alloc] initWithGlyph:@"speaker"];
    _volume.frame = CGRectMake(X(3), Y(2), u, span2);
    _volume.changed = ^(float v) { MGVolumeSet(v); };
    [self _addModule:_volume];

    // Do Not Disturb
    _dnd = [[MGWideToggle alloc] initWithGlyph:@"moon" title:@"Ne pas déranger"];
    _dnd.frame = CGRectMake(X(0), Y(3), span2, u);
    __weak MGWideToggle *wdnd = _dnd;
    _dnd.tapAction = ^{
        BOOL on = !wdnd.on;
        wdnd.on = on;
        MGToggleSet(MGToggleDND, on);
    };
    [self _addModule:_dnd];

    // flashlight + launchers
    MGRoundButton *torch = [self _toggleButton:MGToggleFlashlight glyph:@"flashlight" onColor:[UIColor whiteColor] glyphOn:Hex(0x1C1C1E)];
    torch.frame = CGRectMake(X(0), Y(4), u, u);
    [self _addModule:torch];
    NSArray *launch = @[@[@"timer", @"com.apple.mobiletimer"], @[@"calculator", @"com.apple.calculator"], @[@"camera", @"com.apple.camera"]];
    for (int i = 0; i < 3; i++) {
        MGRoundButton *l = [[MGRoundButton alloc] initWithGlyph:launch[i][0]];
        l.frame = CGRectMake(X(i + 1), Y(4), u, u);
        NSString *bid = launch[i][1];
        __weak MGControlCenter *ws = self;
        l.tapAction = ^{
            [ws dismissAnimated:YES];
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.2 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ MGLaunch(bid); });
        };
        [self _addModule:l];
    }
    MGRoundButton *ns = [self _toggleButton:MGToggleNightShift glyph:@"nightshift" onColor:Hex(0xFF9F0A) glyphOn:[UIColor whiteColor]];
    ns.frame = CGRectMake(X(0), Y(5), u, u);
    [self _addModule:ns];

    _window.hidden = YES;
    MGLog(@"control center built (u=%.0f)", u);
}

- (void)_addModule:(UIView *)v {
    v.tag = kModuleTag;
    [_content addSubview:v];
    [_modules addObject:v];
}

- (MGRoundButton *)_toggleButton:(MGToggle)t glyph:(NSString *)glyph onColor:(UIColor *)on glyphOn:(UIColor *)glyphOn {
    MGRoundButton *b = [[MGRoundButton alloc] initWithGlyph:glyph];
    b.onColor = on;
    b.onGlyphColor = glyphOn;
    __weak MGRoundButton *wb = b;
    __weak MGControlCenter *ws = self;
    b.tapAction = ^{
        BOOL newState = !wb.on;
        wb.on = newState;
        MGToggleSet(t, newState);
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.2 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ [ws _refreshToggles]; });
    };
    _toggles[@(t)] = b;
    return b;
}

// ---- state ------------------------------------------------------------------------

- (void)_refreshToggles {
    [_toggles enumerateKeysAndObjectsUsingBlock:^(NSNumber *k, MGRoundButton *b, BOOL *stop) {
        if (!b.isTracking) b.on = MGToggleGet((MGToggle)k.integerValue);
    }];
    _dnd.on = MGToggleGet(MGToggleDND);
    int pct = MGBatteryPercent();
    _battery.text = pct >= 0 ? [NSString stringWithFormat:@"%d %%", pct] : @"";
}
- (void)_refreshAll {
    [self _refreshToggles];
    if (!_brightness.isTracking) _brightness.value = MGBrightnessGet();
    if (!_volume.isTracking) _volume.value = MGVolumeGet();
    [_media refresh];
}

// ---- presentation progress ----------------------------------------------------------

- (void)_setProgress:(CGFloat)p {
    _progress = p;
    CGFloat c = MAX(0, MIN(1, p)), over = MAX(0, p - 1);
    if (_blurAnimator) _blurAnimator.fractionComplete = c;
    _dim.alpha = c;
    CGSize S = _content.bounds.size;
    CGFloat ax = S.width - 40, ay = 24;
    CGFloat s = 0.86 + 0.14 * c + over * 0.05;
    CGAffineTransform t = CGAffineTransformMakeTranslation(ax, ay - (1 - c) * 36);
    t = CGAffineTransformScale(t, s, s);
    t = CGAffineTransformTranslate(t, -ax, -ay);
    _content.transform = t;
    _content.alpha = MAX(0, MIN(1, c * 1.5 - 0.15));
    for (UIView *v in _modules) {        // modules further down lag behind a little
        CGFloat lag = (1 - c) * (v.center.y - ay) * 0.16;
        v.transform = CGAffineTransformMakeTranslation(0, -lag);
    }
}

- (void)_animateTo:(CGFloat)target velocity:(CGFloat)v {
    _target = target;
    _velocity = v;
    _lastTick = 0;
    if (!_link) {
        _link = [CADisplayLink displayLinkWithTarget:self selector:@selector(_tick:)];
        [_link addToRunLoop:[NSRunLoop mainRunLoop] forMode:NSRunLoopCommonModes];
    }
}

- (void)_tick:(CADisplayLink *)l {
    CFTimeInterval now = l.timestamp;
    double dt = _lastTick > 0 ? MIN(0.05, now - _lastTick) : 1.0 / 60;
    _lastTick = now;
    const double k = 260, damping = 2 * sqrt(k) * 0.82;      // slightly bouncy spring
    for (int i = 0; i < 2; i++) {
        double h = dt / 2;
        double a = -k * (_progress - _target) - damping * _velocity;
        _velocity += a * h;
        _progress += _velocity * h;
    }
    if (_target == 0 && _progress < 0) { _progress = 0; _velocity = 0; }
    [self _setProgress:_progress];
    if (fabs(_progress - _target) < 0.002 && fabs(_velocity) < 0.02) {
        [_link invalidate];
        _link = nil;
        [self _setProgress:_target];
        if (_target == 0) [self _hideNow];
    }
}

- (void)_prepare {
    [self _build];
    if (_visible) return;
    [_link invalidate];
    _link = nil;
    _blur.effect = nil;
    UIVisualEffectView *blur = _blur;
    _blurAnimator = [[UIViewPropertyAnimator alloc] initWithDuration:1.0 curve:UIViewAnimationCurveLinear animations:^{
        blur.effect = [UIBlurEffect effectWithStyle:UIBlurEffectStyleDark];
    }];
    [_blurAnimator pauseAnimation];
    [self _refreshAll];
    [self _setProgress:0];
    _window.hidden = NO;
    _visible = YES;
    [_refreshTimer invalidate];
    _refreshTimer = [NSTimer timerWithTimeInterval:2.0 target:self selector:@selector(_refreshToggles) userInfo:nil repeats:YES];
    [[NSRunLoop mainRunLoop] addTimer:_refreshTimer forMode:NSRunLoopCommonModes];
}

- (void)_hideNow {
    [_link invalidate];
    _link = nil;
    [_refreshTimer invalidate];
    _refreshTimer = nil;
    if (_blurAnimator) {
        if (_blurAnimator.state == UIViewAnimatingStateActive) [_blurAnimator stopAnimation:YES];
        _blurAnimator = nil;
    }
    _blur.effect = nil;
    _window.hidden = YES;
    _visible = NO;
}

// ---- public -------------------------------------------------------------------------

- (void)handlePresentationPan:(UIPanGestureRecognizer *)g {
    CGFloat dist = 300;
    CGFloat ty = [g translationInView:nil].y, vy = [g velocityInView:nil].y;
    switch (g.state) {
        case UIGestureRecognizerStateBegan:
            [self _prepare];
            [self _setProgress:MAX(0, ty / dist)];
            break;
        case UIGestureRecognizerStateChanged: {
            CGFloat p = MAX(0, ty / dist);
            if (p > 1) p = 1 + (p - 1) * 0.3;
            if (!_link) [self _setProgress:p];
            break;
        }
        case UIGestureRecognizerStateEnded:
        case UIGestureRecognizerStateCancelled: {
            CGFloat v = vy / dist;
            BOOL open = g.state == UIGestureRecognizerStateEnded && (_progress > 0.35 || v > 1.0) && v > -0.6;
            [self _animateTo:(open ? 1 : 0) velocity:v];
            break;
        }
        default: break;
    }
}

- (void)dismissAnimated:(BOOL)animated {
    if (!_visible) return;
    if (!animated) { [self _setProgress:0]; [self _hideNow]; return; }
    [self _animateTo:0 velocity:0];
}

// ---- dismissal gestures ---------------------------------------------------------------

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gr shouldReceiveTouch:(UITouch *)touch {
    for (UIView *v = touch.view; v; v = v.superview) {
        if ([v isKindOfClass:[MGSlider class]]) return NO;                         // sliders own vertical drags
        if ([gr isKindOfClass:[UITapGestureRecognizer class]] && v.tag == kModuleTag) return NO;
    }
    return YES;
}

- (void)_backgroundTap:(UITapGestureRecognizer *)t { [self dismissAnimated:YES]; }

- (void)_dismissPan:(UIPanGestureRecognizer *)g {
    CGFloat dist = 320;
    CGFloat ty = [g translationInView:g.view].y, vy = [g velocityInView:g.view].y;
    switch (g.state) {
        case UIGestureRecognizerStateBegan:
            [_link invalidate];
            _link = nil;
            break;
        case UIGestureRecognizerStateChanged: {
            CGFloat p = ty < 0 ? 1 + ty / dist : 1 + (ty / dist) * 0.15;
            [self _setProgress:MAX(0, p)];
            break;
        }
        case UIGestureRecognizerStateEnded:
        case UIGestureRecognizerStateCancelled: {
            CGFloat v = vy / dist;
            BOOL close = _progress < 0.75 || v < -0.9;
            [self _animateTo:(close ? 0 : 1) velocity:v];
            break;
        }
        default: break;
    }
}
@end
