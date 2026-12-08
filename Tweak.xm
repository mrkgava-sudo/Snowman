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
    CGFloat _rootVelocity;
    CGFloat _groundY;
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

        // Local coordinates are relative to the snowman's feet.
        const CGPoint anchors[8] = {
            {0, -22}, {0, -61}, {0, -94}, {-32, -63},
            {32, -63}, {14, -94}, {0, -119}, {0, -83}
        };
        const CGFloat radii[8] = {28, 21, 15, 5, 5, 4, 12, 16};
        for (NSInteger i = 0; i < 8; i++) {
            _parts[i].anchor = anchors[i];
            _parts[i].radius = radii[i];
            _parts[i].kind = i;
            _parts[i].position = CGPointMake(CGRectGetMidX(frame) + anchors[i].x,
                                              58.0 + anchors[i].y);
        }
        _phase = 0; // emerge and drop
        _phaseStarted = CACurrentMediaTime();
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

- (CGPoint)targetForPart:(NSInteger)i {
    return CGPointMake(CGRectGetMidX(self.bounds) + _rootX + _parts[i].anchor.x,
                       _groundY + _parts[i].anchor.y);
}

- (void)step:(CADisplayLink *)link {
    CFTimeInterval now = CACurrentMediaTime();
    CGFloat dt = (CGFloat)MIN(0.04, MAX(0.001, now - _lastFrame));
    _lastFrame = now;
    if (CGRectIsEmpty(self.bounds)) return;

    _groundY = CGRectGetHeight(self.bounds) - 155.0;
    CFTimeInterval elapsed = now - _phaseStarted;

    if (_phase == 0) {
        // The assembled character drops out from the top-center cutout.
        for (NSInteger i = 0; i < 8; i++) {
            CGPoint target = [self targetForPart:i];
            if (elapsed < 0.08) {
                _parts[i].position = CGPointMake(CGRectGetMidX(self.bounds) + _parts[i].anchor.x,
                                                  58 + _parts[i].anchor.y);
            }
            CGFloat dy = target.y - _parts[i].position.y;
            _parts[i].velocity.y += 1550.0 * dt;
            _parts[i].position.y += _parts[i].velocity.y * dt;
            if (_parts[i].position.y >= target.y) {
                _parts[i].position.y = target.y;
                _parts[i].velocity.y = 0;
            }
            _parts[i].position.x = target.x;
            (void)dy;
        }
        if (elapsed > 1.25) {
            _phase = 1;
            _phaseStarted = now;
        }
    } else if (_phase == 1) {
        // While assembled, the whole snowman slides with device tilt.
        _rootVelocity += _tiltX * 720.0 * dt;
        _rootVelocity *= powf(0.12f, dt);
        _rootX += _rootVelocity * dt;
        CGFloat limit = CGRectGetWidth(self.bounds) * 0.5 - 45.0;
        _rootX = MIN(limit, MAX(-limit, _rootX));
        for (NSInteger i = 0; i < 8; i++) _parts[i].position = [self targetForPart:i];

        if (fabs(_tiltX) > 0.57 && elapsed > 0.8) {
            _phase = 2;
            _phaseStarted = now;
            for (NSInteger i = 0; i < 8; i++) {
                _parts[i].velocity = CGPointMake(_tiltX * (110 + i * 13),
                                                  -90 - (i % 3) * 35);
            }
        }
    } else if (_phase == 2) {
        // Every piece has its own velocity and collides with screen edges.
        for (NSInteger i = 0; i < 8; i++) {
            SnowPart *part = &_parts[i];
            part->velocity.x += _tiltX * 980.0 * dt;
            part->velocity.y += 520.0 * dt;
            part->velocity.x *= powf(0.985f, dt * 60.0f);
            part->position.x += part->velocity.x * dt;
            part->position.y += part->velocity.y * dt;

            CGFloat floorY = _groundY + part->anchor.y;
            if (part->position.y > floorY + 10) {
                part->position.y = floorY + 10;
                part->velocity.y *= -0.28;
                part->velocity.x *= 0.78;
                if (fabs(part->velocity.y) < 24) part->velocity.y = 0;
            }
            CGFloat edge = part->radius + 2;
            if (part->position.x < edge) {
                part->position.x = edge;
                part->velocity.x = fabs(part->velocity.x) * 0.45;
            } else if (part->position.x > CGRectGetWidth(self.bounds) - edge) {
                part->position.x = CGRectGetWidth(self.bounds) - edge;
                part->velocity.x = -fabs(part->velocity.x) * 0.45;
            }
        }
        if (elapsed > 3.2) {
            _phase = 3;
            _phaseStarted = now;
        }
    } else if (_phase == 3) {
        // Pieces fly home one after another instead of snapping together.
        CGFloat duration = 1.65;
        for (NSInteger i = 0; i < 8; i++) {
            CGFloat delay = i * 0.16;
            CGFloat progress = MIN(1.0, MAX(0.0, (elapsed - delay) / duration));
            progress = progress * progress * (3.0 - 2.0 * progress);
            CGPoint target = [self targetForPart:i];
            _parts[i].position.x += (target.x - _parts[i].position.x) * (0.045 + progress * 0.20);
            _parts[i].position.y += (target.y - _parts[i].position.y) * (0.045 + progress * 0.20);
        }
        if (elapsed > 3.0) {
            _phase = 4;
            _phaseStarted = now;
        }
    } else if (_phase == 4) {
        // Small pause, then the snowman returns to the Dynamic Island.
        CGFloat progress = MIN(1.0, elapsed / 1.15);
        CGFloat eased = progress * progress * (3.0 - 2.0 * progress);
        CGFloat startY = CGRectGetHeight(self.bounds) - 155.0;
        CGFloat topY = 62.0;
        for (NSInteger i = 0; i < 8; i++) {
            CGPoint target = [self targetForPart:i];
            _parts[i].position.x = target.x;
            _parts[i].position.y = (startY + _parts[i].anchor.y) +
                ((topY + _parts[i].anchor.y) - (startY + _parts[i].anchor.y)) * eased;
        }
        if (elapsed > 1.35) {
            _phase = 0;
            _phaseStarted = now;
            _rootX = 0;
            _rootVelocity = 0;
            for (NSInteger i = 0; i < 8; i++) _parts[i].velocity = CGPointZero;
        }
    }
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
    for (NSInteger i = 0; i < 8; i++) [self drawPart:_parts[i] context:ctx];
}
@end

static SnowmanWindow *gSnowmanWindow;

%ctor {
    @autoreleasepool {
        dispatch_async(dispatch_get_main_queue(), ^{
            // Wait until the injected application has an active window scene.
            __block void (^installWindow)(void);
            installWindow = ^{
                if (gSnowmanWindow) {
                    installWindow = nil;
                    return;
                }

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
                                   dispatch_get_main_queue(), installWindow);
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
                installWindow = nil;
            };

            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.0 * NSEC_PER_SEC)),
                           dispatch_get_main_queue(), installWindow);
        });
    }
}
