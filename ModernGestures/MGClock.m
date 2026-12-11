// Gestes modernes 2 — big lock-screen clock (date above a bold time), self-updating.
#import "MG.h"

@implementation MGClockView {
    UILabel *_date, *_time;
    NSDateFormatter *_dateFmt, *_timeFmt;
    NSTimer *_timer;
}

+ (CGFloat)preferredHeight { return 140; }

- (instancetype)initWithFrame:(CGRect)f {
    if ((self = [super initWithFrame:f])) {
        self.userInteractionEnabled = NO;
        self.backgroundColor = [UIColor clearColor];
        _date = [UILabel new];
        _date.font = [UIFont systemFontOfSize:20 weight:UIFontWeightSemibold];
        _date.textColor = [UIColor colorWithWhite:1 alpha:0.9];
        _date.textAlignment = NSTextAlignmentCenter;
        _time = [UILabel new];
        _time.font = [UIFont systemFontOfSize:96 weight:UIFontWeightBold];
        _time.textColor = [UIColor whiteColor];
        _time.textAlignment = NSTextAlignmentCenter;
        _time.adjustsFontSizeToFitWidth = YES;
        _time.minimumScaleFactor = 0.6;
        for (UILabel *l in @[_date, _time]) {
            l.layer.shadowColor = [UIColor blackColor].CGColor;
            l.layer.shadowOpacity = 0.2;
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
        [self _update];
    }
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = self.bounds.size.width;
    _date.frame = CGRectMake(12, 14, w - 24, 24);
    _time.frame = CGRectMake(10, 30, w - 20, 104);
}

- (void)didMoveToWindow {
    [super didMoveToWindow];
    [_timer invalidate];
    _timer = nil;
    if (self.window) {
        [self _update];
        _timer = [NSTimer timerWithTimeInterval:5 target:self selector:@selector(_update) userInfo:nil repeats:YES];
        [[NSRunLoop mainRunLoop] addTimer:_timer forMode:NSRunLoopCommonModes];
    }
}

- (void)_update {
    NSDate *d = [NSDate date];
    NSString *ds = [_dateFmt stringFromDate:d];
    if (ds.length) ds = [[[ds substringToIndex:1] uppercaseString] stringByAppendingString:[ds substringFromIndex:1]];
    NSString *ts = [_timeFmt stringFromDate:d];
    if (_timeFmt.AMSymbol) ts = [ts stringByReplacingOccurrencesOfString:_timeFmt.AMSymbol withString:@""];
    if (_timeFmt.PMSymbol) ts = [ts stringByReplacingOccurrencesOfString:_timeFmt.PMSymbol withString:@""];
    _date.text = ds;
    _time.text = [ts stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
}
@end
