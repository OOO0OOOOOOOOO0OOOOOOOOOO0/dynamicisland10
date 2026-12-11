// Gestes modernes 2 — original vector glyphs, drawn in a unit square.
#import "MG.h"

static CGRect gR;
static inline CGPoint P(CGFloat x, CGFloat y) { return CGPointMake(gR.origin.x + x * gR.size.width, gR.origin.y + y * gR.size.height); }
static inline CGFloat L(CGFloat v) { return v * gR.size.width; }
static inline CGRect RR(CGFloat x, CGFloat y, CGFloat w, CGFloat h) { return CGRectMake(P(x, y).x, P(x, y).y, L(w), L(h)); }

static UIBezierPath *Arc(CGFloat cx, CGFloat cy, CGFloat r, CGFloat a0, CGFloat a1) {
    return [UIBezierPath bezierPathWithArcCenter:P(cx, cy) radius:L(r) startAngle:a0 * M_PI / 180 endAngle:a1 * M_PI / 180 clockwise:YES];
}
static void Stroke(UIBezierPath *p, CGFloat w) {
    p.lineWidth = L(w); p.lineCapStyle = kCGLineCapRound; p.lineJoinStyle = kCGLineJoinRound; [p stroke];
}
static UIBezierPath *Poly(const CGFloat *pts, int n) {
    UIBezierPath *b = [UIBezierPath bezierPath];
    for (int i = 0; i < n; i++) {
        CGPoint q = P(pts[2 * i], pts[2 * i + 1]);
        if (i == 0) [b moveToPoint:q]; else [b addLineToPoint:q];
    }
    [b closePath];
    return b;
}
static void Clear(UIBezierPath *p) {
    CGContextRef c = UIGraphicsGetCurrentContext();
    CGContextSaveGState(c);
    CGContextSetBlendMode(c, kCGBlendModeClear);
    [p fill];
    CGContextRestoreGState(c);
}

void MGDrawGlyph(NSString *n, CGRect rect, UIColor *color) {
    CGFloat s = MIN(rect.size.width, rect.size.height);
    gR = CGRectMake(rect.origin.x + (rect.size.width - s) / 2, rect.origin.y + (rect.size.height - s) / 2, s, s);
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    [color setFill]; [color setStroke];

    if ([n isEqualToString:@"airplane"]) {
        CGContextSaveGState(ctx);
        CGPoint c = P(0.5, 0.5);
        CGContextTranslateCTM(ctx, c.x, c.y); CGContextRotateCTM(ctx, M_PI / 4); CGContextTranslateCTM(ctx, -c.x, -c.y);
        [[UIBezierPath bezierPathWithRoundedRect:RR(0.45, 0.06, 0.10, 0.86) cornerRadius:L(0.05)] fill];
        const CGFloat wing[] = {0.5, 0.36, 0.06, 0.60, 0.06, 0.67, 0.5, 0.55, 0.94, 0.67, 0.94, 0.60};
        [Poly(wing, 6) fill];
        const CGFloat tail[] = {0.5, 0.76, 0.30, 0.88, 0.30, 0.93, 0.5, 0.87, 0.70, 0.93, 0.70, 0.88};
        [Poly(tail, 6) fill];
        CGContextRestoreGState(ctx);
    } else if ([n isEqualToString:@"antenna"]) {
        UIBezierPath *mast = [UIBezierPath bezierPath];
        [mast moveToPoint:P(0.5, 0.46)]; [mast addLineToPoint:P(0.5, 0.9)];
        Stroke(mast, 0.08);
        [[UIBezierPath bezierPathWithOvalInRect:RR(0.42, 0.30, 0.16, 0.16)] fill];
        for (int i = 0; i < 2; i++) {
            CGFloat r = 0.2 + 0.15 * i;
            Stroke(Arc(0.5, 0.38, r, 140, 220), 0.07);
            Stroke(Arc(0.5, 0.38, r, -40, 40), 0.07);
        }
    } else if ([n isEqualToString:@"wifi"]) {
        for (int i = 0; i < 3; i++) Stroke(Arc(0.5, 0.80, 0.16 + 0.17 * i, 225, 315), 0.085);
        [[UIBezierPath bezierPathWithOvalInRect:RR(0.43, 0.73, 0.14, 0.14)] fill];
    } else if ([n isEqualToString:@"bluetooth"]) {
        UIBezierPath *b = [UIBezierPath bezierPath];
        [b moveToPoint:P(0.30, 0.31)]; [b addLineToPoint:P(0.69, 0.66)]; [b addLineToPoint:P(0.50, 0.85)];
        [b addLineToPoint:P(0.50, 0.15)]; [b addLineToPoint:P(0.69, 0.34)]; [b addLineToPoint:P(0.30, 0.69)];
        Stroke(b, 0.075);
    } else if ([n isEqualToString:@"rotationlock"]) {
        UIBezierPath *a = Arc(0.5, 0.5, 0.38, -50, 250);
        Stroke(a, 0.07);
        CGPoint e = P(0.5 + 0.38 * cos(-50 * M_PI / 180), 0.5 + 0.38 * sin(-50 * M_PI / 180));
        UIBezierPath *h = [UIBezierPath bezierPath];
        [h moveToPoint:CGPointMake(e.x - L(0.14), e.y - L(0.02))]; [h addLineToPoint:e]; [h addLineToPoint:CGPointMake(e.x + L(0.01), e.y + L(0.14))];
        Stroke(h, 0.07);
        [[UIBezierPath bezierPathWithRoundedRect:RR(0.36, 0.47, 0.28, 0.21) cornerRadius:L(0.04)] fill];
        Stroke(Arc(0.5, 0.47, 0.085, 180, 360), 0.055);
    } else if ([n isEqualToString:@"battery"]) {
        Stroke([UIBezierPath bezierPathWithRoundedRect:RR(0.1, 0.33, 0.68, 0.34) cornerRadius:L(0.08)], 0.06);
        [[UIBezierPath bezierPathWithRoundedRect:RR(0.81, 0.43, 0.07, 0.14) cornerRadius:L(0.03)] fill];
        [[UIBezierPath bezierPathWithRoundedRect:RR(0.17, 0.40, 0.24, 0.20) cornerRadius:L(0.03)] fill];
    } else if ([n isEqualToString:@"moon"]) {
        CGContextSaveGState(ctx);
        UIBezierPath *big = [UIBezierPath bezierPathWithOvalInRect:RR(0.16, 0.16, 0.68, 0.68)];
        [big fill];
        Clear([UIBezierPath bezierPathWithOvalInRect:RR(0.36, 0.06, 0.58, 0.58)]);
        CGContextRestoreGState(ctx);
    } else if ([n isEqualToString:@"sun"]) {
        [[UIBezierPath bezierPathWithOvalInRect:RR(0.34, 0.34, 0.32, 0.32)] fill];
        for (int i = 0; i < 8; i++) {
            CGFloat a = i * M_PI / 4;
            UIBezierPath *r = [UIBezierPath bezierPath];
            [r moveToPoint:P(0.5 + 0.27 * cos(a), 0.5 + 0.27 * sin(a))];
            [r addLineToPoint:P(0.5 + 0.38 * cos(a), 0.5 + 0.38 * sin(a))];
            Stroke(r, 0.07);
        }
    } else if ([n isEqualToString:@"nightshift"]) {
        Stroke([UIBezierPath bezierPathWithOvalInRect:RR(0.31, 0.31, 0.38, 0.38)], 0.06);
        UIBezierPath *half = Arc(0.5, 0.5, 0.19, 90, 270);
        [half closePath]; [half fill];
        for (int i = 0; i < 8; i++) {
            CGFloat a = i * M_PI / 4;
            UIBezierPath *r = [UIBezierPath bezierPath];
            [r moveToPoint:P(0.5 + 0.30 * cos(a), 0.5 + 0.30 * sin(a))];
            [r addLineToPoint:P(0.5 + 0.40 * cos(a), 0.5 + 0.40 * sin(a))];
            Stroke(r, 0.06);
        }
    } else if ([n isEqualToString:@"speaker"]) {
        const CGFloat body[] = {0.08, 0.38, 0.26, 0.38, 0.48, 0.18, 0.48, 0.82, 0.26, 0.62, 0.08, 0.62};
        UIBezierPath *b = Poly(body, 6);
        b.lineJoinStyle = kCGLineJoinRound; b.lineWidth = L(0.05);
        [b fill]; [b stroke];
        Stroke(Arc(0.48, 0.5, 0.17, -45, 45), 0.075);
        Stroke(Arc(0.48, 0.5, 0.32, -45, 45), 0.075);
    } else if ([n isEqualToString:@"flashlight"]) {
        const CGFloat head[] = {0.32, 0.10, 0.68, 0.10, 0.63, 0.30, 0.37, 0.30};
        [Poly(head, 4) fill];
        [[UIBezierPath bezierPathWithRoundedRect:RR(0.38, 0.33, 0.24, 0.57) cornerRadius:L(0.05)] fill];
        Clear([UIBezierPath bezierPathWithOvalInRect:RR(0.455, 0.46, 0.09, 0.09)]);
    } else if ([n isEqualToString:@"timer"]) {
        Stroke([UIBezierPath bezierPathWithOvalInRect:RR(0.15, 0.2, 0.7, 0.7)], 0.07);
        [[UIBezierPath bezierPathWithRoundedRect:RR(0.42, 0.06, 0.16, 0.08) cornerRadius:L(0.03)] fill];
        UIBezierPath *h = [UIBezierPath bezierPath];
        [h moveToPoint:P(0.5, 0.55)]; [h addLineToPoint:P(0.5, 0.34)];
        Stroke(h, 0.07);
        [[UIBezierPath bezierPathWithOvalInRect:RR(0.45, 0.5, 0.1, 0.1)] fill];
    } else if ([n isEqualToString:@"calculator"]) {
        [[UIBezierPath bezierPathWithRoundedRect:RR(0.22, 0.10, 0.56, 0.80) cornerRadius:L(0.1)] fill];
        Clear([UIBezierPath bezierPathWithRoundedRect:RR(0.31, 0.19, 0.38, 0.15) cornerRadius:L(0.03)]);
        for (int r = 0; r < 3; r++) for (int c = 0; c < 3; c++)
            Clear([UIBezierPath bezierPathWithOvalInRect:RR(0.31 + c * 0.14, 0.42 + r * 0.14, 0.1, 0.1)]);
    } else if ([n isEqualToString:@"camera"]) {
        [[UIBezierPath bezierPathWithRoundedRect:RR(0.08, 0.30, 0.84, 0.54) cornerRadius:L(0.1)] fill];
        [[UIBezierPath bezierPathWithRoundedRect:RR(0.34, 0.19, 0.32, 0.15) cornerRadius:L(0.05)] fill];
        Clear([UIBezierPath bezierPathWithOvalInRect:RR(0.32, 0.39, 0.36, 0.36)]);
        [[UIBezierPath bezierPathWithOvalInRect:RR(0.40, 0.47, 0.20, 0.20)] fill];
    } else if ([n isEqualToString:@"play"]) {
        const CGFloat t[] = {0.28, 0.16, 0.84, 0.5, 0.28, 0.84};
        UIBezierPath *b = Poly(t, 3); b.lineJoinStyle = kCGLineJoinRound; b.lineWidth = L(0.08); [b fill]; [b stroke];
    } else if ([n isEqualToString:@"pause"]) {
        [[UIBezierPath bezierPathWithRoundedRect:RR(0.24, 0.16, 0.18, 0.68) cornerRadius:L(0.04)] fill];
        [[UIBezierPath bezierPathWithRoundedRect:RR(0.58, 0.16, 0.18, 0.68) cornerRadius:L(0.04)] fill];
    } else if ([n isEqualToString:@"next"] || [n isEqualToString:@"prev"]) {
        CGContextSaveGState(ctx);
        if ([n isEqualToString:@"prev"]) {
            CGPoint c = P(0.5, 0.5);
            CGContextTranslateCTM(ctx, c.x, c.y); CGContextScaleCTM(ctx, -1, 1); CGContextTranslateCTM(ctx, -c.x, -c.y);
        }
        const CGFloat a[] = {0.06, 0.22, 0.48, 0.5, 0.06, 0.78};
        const CGFloat b[] = {0.48, 0.22, 0.90, 0.5, 0.48, 0.78};
        [Poly(a, 3) fill]; [Poly(b, 3) fill];
        CGContextRestoreGState(ctx);
    } else if ([n isEqualToString:@"note"]) {
        UIBezierPath *st = [UIBezierPath bezierPath];
        [st moveToPoint:P(0.40, 0.70)]; [st addLineToPoint:P(0.40, 0.18)]; [st addLineToPoint:P(0.76, 0.10)]; [st addLineToPoint:P(0.76, 0.62)];
        Stroke(st, 0.07);
        [[UIBezierPath bezierPathWithOvalInRect:RR(0.20, 0.62, 0.22, 0.17)] fill];
        [[UIBezierPath bezierPathWithOvalInRect:RR(0.56, 0.54, 0.22, 0.17)] fill];
    }
}

@implementation MGGlyphView
- (instancetype)initWithGlyph:(NSString *)glyph {
    if ((self = [super initWithFrame:CGRectZero])) {
        _glyph = [glyph copy];
        _color = [UIColor whiteColor];
        self.opaque = NO;
        self.backgroundColor = [UIColor clearColor];
        self.userInteractionEnabled = NO;
        self.contentMode = UIViewContentModeRedraw;
    }
    return self;
}
- (void)setGlyph:(NSString *)g { _glyph = [g copy]; [self setNeedsDisplay]; }
- (void)setColor:(UIColor *)c { _color = c; [self setNeedsDisplay]; }
- (void)drawRect:(CGRect)rect { if (_glyph) MGDrawGlyph(_glyph, self.bounds, _color ?: [UIColor whiteColor]); }
@end
