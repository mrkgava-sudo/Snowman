#import <UIKit/UIKit.h>
#import <CoreMotion/CoreMotion.h>
#import <QuartzCore/QuartzCore.h>
#import <math.h>

typedef struct {
    CGPoint position;
    CGPoint velocity;
    CGPoint anchor;
    CGFloat radius;
    NSInteger kind;
} SnowPart;

@interface SnowmanView : UIView {
    CMMotionManager *_motion;
    CADisplayLink *_displayLink;
    SnowPart _parts[8];
    NSInteger _phase;
    CFTimeInterval _phaseStarted;
    CFTimeInterval _lastFrame;
    CGFloat _tiltX;
    CGFloat _tiltY;
    CGFloat _rootX;
    CGFloat _rootY;
    CGFloat _rootVelocity;
    CGFloat _rootVelocityY;
}
- (void)start;
@end

@interface SnowmanWindow : UIWindow
@end

@implementation SnowmanWindow
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    return nil; // Never intercept touches in the app underneath.
}
@end

@implementation SnowmanView

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        self.backgroundColor = UIColor.clearColor;
        self.opaque = NO;
        self.userInteractionEnabled = NO;
        self.contentScaleFactor = UIScreen.mainScreen.scale;
        _motion = [CMMotionManager new];
        _motion.deviceMotionUpdateInterval = 1.0 / 30.0;

        // Compact local model: the complete character is drawn at 34% scale.
        const CGPoint anchors[8] = {
            {0, -22}, {0, -61}, {0, -94}, {-32, -63},
            {32, -63}, {14, -94}, {0, -119}, {0, -83}
        };
        const CGFloat radii[8] = {28, 21, 15, 5, 5, 4, 12, 16};
        for (NSInteger i = 0; i < 8; i++) {
            _parts[i].anchor = anchors[i];
            _parts[i].radius = radii[i];
            _parts[i].kind = i;
            _parts[i].position = anchors[i];
        }
    }
    return self;
}

- (void)start {
    if (_motion.deviceMotionAvailable) {
        [_motion startDeviceMotionUpdatesToQueue:NSOperationQueue.mainQueue
                                     withHandler:^(CMDeviceMotion *motion, NSError *error) {
            if (!error && motion) {
                self->_tiltX = motion.gravity.x;
                self->_tiltY = motion.gravity.y;
            }
        }];
    }
    _lastFrame = CACurrentMediaTime();
    _displayLink = [CADisplayLink displayLinkWithTarget:self selector:@selector(step:)];
    [_displayLink addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
}

- (void)dealloc {
    [_displayLink invalidate];
    [_motion stopDeviceMotionUpdates];
}

- (void)step:(CADisplayLink *)link {
    CFTimeInterval now = CACurrentMediaTime();
    CGFloat dt = (CGFloat)MIN(0.033, MAX(0.001, now - _lastFrame));
    _lastFrame = now;
    if (CGRectIsEmpty(self.bounds)) return;

    // X is the phone's left/right tilt; Z tracks forward/back tilt.
    // Spring motion gives the little character a quick launch and soft return.
    CGFloat targetX = MIN(86.0, MAX(-86.0, _tiltX * 112.0));
    CGFloat targetY = MIN(150.0, MAX(-150.0, -_tiltY * 205.0));

    _rootVelocity += (targetX - _rootX) * 25.0 * dt;
    _rootVelocity *= expf(-7.2f * dt);
    _rootX += _rootVelocity * dt;

    _rootVelocityY += (targetY - _rootY) * 22.0 * dt;
    _rootVelocityY *= expf(-6.2f * dt);
    _rootY += _rootVelocityY * dt;

    _rootX = MIN(92.0, MAX(-92.0, _rootX));
    _rootY = MIN(165.0, MAX(-165.0, _rootY));

    [self setNeedsDisplay];
}

- (void)drawPart:(SnowPart)part context:(CGContextRef)ctx {
    CGFloat x = part.position.x;
    CGFloat y = part.position.y;
    CGContextSaveGState(ctx);
    switch (part.kind) {
        case 0:
        case 1:
        case 2: {
            CGFloat r = part.kind == 0 ? 27 : (part.kind == 1 ? 20 : 14);
            CGRect rect = CGRectMake(x-r, y-r, r*2, r*2);
            CGContextSetFillColorWithColor(ctx, [UIColor colorWithWhite:0.97 alpha:1].CGColor);
            CGContextSetStrokeColorWithColor(ctx, [UIColor colorWithWhite:0.78 alpha:1].CGColor);
            CGContextSetLineWidth(ctx, 1.2);
            CGContextAddEllipseInRect(ctx, rect);
            CGContextDrawPath(ctx, kCGPathFillStroke);
            if (part.kind == 2) {
                CGContextSetFillColorWithColor(ctx, UIColor.blackColor.CGColor);
                CGContextFillEllipseInRect(ctx, CGRectMake(x-5, y-3, 2.8, 2.8));
                CGContextFillEllipseInRect(ctx, CGRectMake(x+3, y-3, 2.8, 2.8));
                CGContextSetFillColorWithColor(ctx, [UIColor orangeColor].CGColor);
                CGContextMoveToPoint(ctx, x+1, y+1);
                CGContextAddLineToPoint(ctx, x+13, y+5);
                CGContextAddLineToPoint(ctx, x+1, y+7);
                CGContextClosePath(ctx);
                CGContextFillPath(ctx);
            }
            break;
        }
        case 3:
        case 4: {
            CGContextSetStrokeColorWithColor(ctx, [UIColor colorWithRed:0.42 green:0.25 blue:0.12 alpha:1].CGColor);
            CGContextSetLineWidth(ctx, 4);
            CGContextMoveToPoint(ctx, x, y);
            CGContextAddLineToPoint(ctx, x + (part.kind == 3 ? -18 : 18), y - 10);
            CGContextStrokePath(ctx);
            break;
        }
        case 5: {
            CGContextSetFillColorWithColor(ctx, [UIColor colorWithRed:0.95 green:0.38 blue:0.12 alpha:1].CGColor);
            CGContextFillEllipseInRect(ctx, CGRectMake(x-4, y-4, 8, 8));
            break;
        }
        case 6: {
            CGContextSetFillColorWithColor(ctx, [UIColor colorWithRed:0.18 green:0.16 blue:0.22 alpha:1].CGColor);
            CGContextFillRect(ctx, CGRectMake(x-13, y-8, 26, 6));
            CGContextFillRect(ctx, CGRectMake(x-9, y-24, 18, 17));
            break;
        }
        case 7: {
            CGContextSetFillColorWithColor(ctx, [UIColor colorWithRed:0.20 green:0.52 blue:0.88 alpha:1].CGColor);
            CGContextFillRect(ctx, CGRectMake(x-17, y-5, 34, 9));
            break;
        }
    }
    CGContextRestoreGState(ctx);
}

- (void)drawRect:(CGRect)rect {
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    if (!ctx) return;

    // Keep the snowman centered on Dynamic Island, not at screen center vertically.
    CGContextSaveGState(ctx);
    CGContextTranslateCTM(ctx, CGRectGetMidX(self.bounds) + _rootX, 73.0 + _rootY);
    CGContextScaleCTM(ctx, 0.34, 0.34);

    for (NSInteger i = 0; i < 8; i++) {
        SnowPart part = _parts[i];
        part.position = part.anchor;
        [self drawPart:part context:ctx];
    }
    CGContextRestoreGState(ctx);
}
@end

static SnowmanWindow *gSnowmanWindow;

static void SnowmanInstallWindow(void) {
    if (gSnowmanWindow) return;

    UIWindowScene *activeScene = nil;
    for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
        if ([scene isKindOfClass:UIWindowScene.class] &&
            scene.activationState == UISceneActivationStateForegroundActive) {
            activeScene = (UIWindowScene *)scene;
            break;
        }
    }

    if (!activeScene) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{
            SnowmanInstallWindow();
        });
        return;
    }

    CGRect frame = activeScene.coordinateSpace.bounds;
    SnowmanWindow *window = [[SnowmanWindow alloc] initWithWindowScene:activeScene];
    window.frame = frame;
    UIViewController *controller = [UIViewController new];
    SnowmanView *view = [[SnowmanView alloc] initWithFrame:frame];
    controller.view = view;
    window.rootViewController = controller;
    window.windowLevel = UIWindowLevelAlert + 1;
    window.backgroundColor = UIColor.clearColor;
    window.opaque = NO;
    window.hidden = NO;
    gSnowmanWindow = window;
    [window makeKeyAndVisible];
    [view start];
    NSLog(@"[Snowman] Overlay attached to active UIWindowScene");
}

%ctor {
    @autoreleasepool {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.0 * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{
            SnowmanInstallWindow();
        });
    }
}
