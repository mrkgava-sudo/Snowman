#import <UIKit/UIKit.h>
#import <CoreMotion/CoreMotion.h>
#import <QuartzCore/QuartzCore.h>
#import <math.h>

typedef NS_ENUM(NSInteger, PersonPart) {
    PartHead, PartChest, PartPelvis, PartLeftElbow, PartRightElbow,
    PartLeftHand, PartRightHand, PartLeftKnee, PartRightKnee,
    PartLeftFoot, PartRightFoot, PartCount
};

typedef struct {
    CGPoint p;
    CGPoint v;
    CGFloat mass;
    CGFloat radius;
} BodyNode;

typedef struct {
    NSInteger a;
    NSInteger b;
    CGFloat rest;
    CGFloat stiffness;
    CGFloat damping;
} BodyLink;

static inline CGFloat SMClamp(CGFloat v, CGFloat lo, CGFloat hi) {
    return MIN(hi, MAX(lo, v));
}
static inline CGPoint SMAdd(CGPoint a, CGPoint b) {
    return CGPointMake(a.x+b.x, a.y+b.y);
}
static inline CGPoint SMSub(CGPoint a, CGPoint b) {
    return CGPointMake(a.x-b.x, a.y-b.y);
}
static inline CGPoint SMMul(CGPoint a, CGFloat s) {
    return CGPointMake(a.x*s, a.y*s);
}

@interface SnowmanView : UIView {
    CMMotionManager *_motion;
    CADisplayLink *_displayLink;
    BodyNode _nodes[PartCount];
    CGPoint _gravity;
    CGPoint _userAcceleration;
    CGFloat _rotationRate;
    CGFloat _anchorY;
    CGFloat _leftGrip;
    CGFloat _rightGrip;
    BOOL _leftAttached;
    BOOL _rightAttached;
    BOOL _fallen;
    BOOL _graveShown;
    CGFloat _fallRotation;
    CFTimeInterval _respawnAt;
    CFTimeInterval _lastFrame;
    CFTimeInterval _lastMotionTime;
    NSInteger _deaths;
    CGFloat _screenWidth;
    CGFloat _screenHeight;
    CGFloat _gazeY;
    CGFloat _focusAmount;
    CFTimeInterval _focusUntil;
    CGFloat _focusVelocity;
}
- (void)handleReadingSwipe:(CGFloat)deltaY;
- (void)start;
@end

@interface SnowmanWindow : UIWindow
@end

@implementation SnowmanWindow
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    return nil; // Transparent overlay: never blocks the app below.
}
- (BOOL)canBecomeKeyWindow { return NO; }
@end

@implementation SnowmanView

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        self.backgroundColor = UIColor.clearColor;
        self.opaque = NO;
        self.userInteractionEnabled = NO;
        self.contentScaleFactor = UIScreen.mainScreen.scale;
        _screenWidth = CGRectGetWidth(frame);
        _screenHeight = CGRectGetHeight(frame);
        _motion = [CMMotionManager new];
        _motion.deviceMotionUpdateInterval = 1.0 / 60.0;
        _gravity = CGPointZero;
        _userAcceleration = CGPointZero;
        _leftAttached = YES;
        _rightAttached = YES;
        [self resetPerson];
    }
    return self;
}

- (CGPoint)anchorForHand:(BOOL)left {
    CGFloat x = CGRectGetMidX(self.bounds) + (left ? -15.0 : 15.0);
    return CGPointMake(x, _anchorY + 5.0);
}

- (void)resetPerson {
    _anchorY = MAX(31.0, self.safeAreaInsets.top * 0.62);
    CGFloat cx = CGRectGetMidX(self.bounds);
    CGPoint start[PartCount] = {
        {cx, _anchorY + 16.4},       // head
        {cx, _anchorY + 30.2},       // chest
        {cx, _anchorY + 45.4},      // pelvis
        {cx - 9.7, _anchorY + 15.5}, // left elbow
        {cx + 9.7, _anchorY + 15.5}, // right elbow
        [self anchorForHand:YES],  // left hand
        [self anchorForHand:NO],   // right hand
        {cx - 5.0, _anchorY + 58.4},// left knee
        {cx + 5.0, _anchorY + 58.4},// right knee
        {cx - 7.6, _anchorY + 71.4},// left foot
        {cx + 7.6, _anchorY + 71.4} // right foot
    };
    for (NSInteger i = 0; i < PartCount; i++) {
        _nodes[i].p = start[i];
        _nodes[i].v = CGPointZero;
        _nodes[i].mass = (i == PartHead ? 0.75 : (i == PartChest || i == PartPelvis ? 1.5 : 0.65));
        _nodes[i].radius = (i == PartHead ? 4.4 : 1.7);
    }
    _leftAttached = YES;
    _rightAttached = YES;
    _leftGrip = 0;
    _rightGrip = 0;
    _fallen = NO;
    _graveShown = NO;
    _fallRotation = 0;
}

- (void)handleReadingSwipe:(CGFloat)deltaY {
    // A vertical content swipe is treated as the user moving through text.
    // Trigger a strong, brief magnifying-glass reaction without moving the head.
    _focusUntil = CACurrentMediaTime() + 1.15;
    _focusAmount = 1.0;
    _focusVelocity = 0.0;
}

- (void)start {
    if (_motion.deviceMotionAvailable) {
        SnowmanView *view = self;
        [_motion startDeviceMotionUpdatesToQueue:NSOperationQueue.mainQueue
                                     withHandler:^(CMDeviceMotion *motion, NSError *error) {
            if (error || !motion) return;
            // Low-pass sensor input to remove tiny gyro/accelerometer noise.
            CGPoint measuredGravity = CGPointMake(motion.gravity.x, -motion.gravity.y);
            CGPoint measuredAcceleration = CGPointMake(motion.userAcceleration.x,
                                                        -motion.userAcceleration.y);
            view->_gravity = SMAdd(SMMul(view->_gravity, 0.82),
                                   SMMul(measuredGravity, 0.18));
            view->_userAcceleration = SMAdd(SMMul(view->_userAcceleration, 0.72),
                                            SMMul(measuredAcceleration, 0.28));
            view->_rotationRate = view->_rotationRate * 0.78 + motion.rotationRate.z * 0.22;
            view->_lastMotionTime = CACurrentMediaTime();
        }];
    }
    _lastFrame = CACurrentMediaTime();
    _displayLink = [CADisplayLink displayLinkWithTarget:self selector:@selector(step:)];
    if (@available(iOS 15.0, *)) _displayLink.preferredFrameRateRange = CAFrameRateRangeMake(30, 60, 60);
    else _displayLink.preferredFramesPerSecond = 60;
    [_displayLink addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
}

- (void)dealloc {
    [_displayLink invalidate];
    [_motion stopDeviceMotionUpdates];
}

- (CGPoint)acceleration {
    // CoreMotion gravity is already normalized. A face-up phone has almost no
    // gravity projected onto the screen, so the character can hang quietly.
    CGFloat gx = _gravity.x * 900.0 + _userAcceleration.x * 190.0;
    CGFloat gy = 65.0 + _gravity.y * 900.0 - _userAcceleration.y * 190.0;
    gx += SMClamp(_rotationRate, -3.5, 3.5) * 22.0;
    return CGPointMake(SMClamp(gx, -1050.0, 1050.0),
                       SMClamp(gy, -900.0, 1050.0));
}

- (void)applyLink:(BodyLink)link dt:(CGFloat)dt {
    BodyNode *a = &_nodes[link.a];
    BodyNode *b = &_nodes[link.b];
    CGPoint delta = SMSub(b->p, a->p);
    CGFloat length = hypot(delta.x, delta.y);
    if (length < 0.001) return;

    CGPoint direction = SMMul(delta, 1.0/length);
    CGFloat invA = ((link.a == PartLeftHand && _leftAttached) ||
                    (link.a == PartRightHand && _rightAttached)) ? 0.0 : 1.0/a->mass;
    CGFloat invB = ((link.b == PartLeftHand && _leftAttached) ||
                    (link.b == PartRightHand && _rightAttached)) ? 0.0 : 1.0/b->mass;
    CGFloat invSum = invA + invB;
    if (invSum < 0.0001) return;

    // Position-based distance constraints keep the tiny skeleton coherent
    // without the spring oscillation that made the old model jitter.
    CGFloat error = length - link.rest;
    CGPoint correction = SMMul(direction, error * 0.72 / invSum);
    a->p = SMAdd(a->p, SMMul(correction, invA));
    b->p = SMSub(b->p, SMMul(correction, invB));

    CGFloat relativeSpeed = (b->v.x-a->v.x)*direction.x +
                            (b->v.y-a->v.y)*direction.y;
    CGFloat damping = 1.0 - exp(-MIN(20.0, link.damping) * dt * 0.8);
    CGFloat impulse = relativeSpeed * damping / invSum;
    a->v = SMAdd(a->v, SMMul(direction, impulse * invA));
    b->v = SMSub(b->v, SMMul(direction, impulse * invB));
}

- (void)applyGrip:(BOOL)left dt:(CGFloat)dt {
    BOOL attached = left ? _leftAttached : _rightAttached;
    if (!attached) return;

    CGFloat tiltLoad = hypot(_gravity.x, _gravity.y);
    CGFloat accelerationLoad = hypot(_userAcceleration.x, _userAcceleration.y);
    CGFloat stress = (tiltLoad > 0.82 ? 0.75 : 0.0) +
                     (accelerationLoad > 2.2 ? 1.0 : 0.0) +
                     (fabs(_rotationRate) > 5.0 ? 0.8 : 0.0);
    CGFloat *grip = left ? &_leftGrip : &_rightGrip;
    *grip = stress > 0.0 ? *grip + dt * stress : MAX(0.0, *grip - dt * 1.8);
    if (*grip > 0.72) {
        if (left) _leftAttached = NO;
        else _rightAttached = NO;
    }
}

- (void)stabilizeSpine {
    // Keep the head above the chest and the pelvis below it. Distance-only
    // links can otherwise fold the torso back on itself under sensor forces.
    BodyNode *head = &_nodes[PartHead];
    BodyNode *chest = &_nodes[PartChest];
    BodyNode *pelvis = &_nodes[PartPelvis];

    CGFloat headDX = SMClamp(head->p.x - chest->p.x, -6.0, 6.0);
    CGFloat headDY = sqrt(MAX(0.0, 12.18*12.18 - headDX*headDX));
    CGPoint wantedHead = CGPointMake(chest->p.x + headDX, chest->p.y - headDY);
    head->p = SMAdd(SMMul(head->p, 0.18), SMMul(wantedHead, 0.82));
    if (head->p.y >= chest->p.y - 6.0) {
        head->p.y = chest->p.y - 6.0;
        head->v.y = MIN(head->v.y, chest->v.y);
    }

    CGFloat pelvisDX = SMClamp(pelvis->p.x - chest->p.x, -7.0, 7.0);
    CGFloat pelvisDY = sqrt(MAX(0.0, 14.28*14.28 - pelvisDX*pelvisDX));
    CGPoint wantedPelvis = CGPointMake(chest->p.x + pelvisDX, chest->p.y + pelvisDY);
    pelvis->p = SMAdd(SMMul(pelvis->p, 0.18), SMMul(wantedPelvis, 0.82));
    if (pelvis->p.y <= chest->p.y + 7.0) {
        pelvis->p.y = chest->p.y + 7.0;
        pelvis->v.y = MAX(pelvis->v.y, chest->v.y);
    }
}

- (void)beginFall {
    if (_fallen) return;
    _fallen = YES;
    _leftAttached = NO;
    _rightAttached = NO;
    _fallRotation = 0;
    _graveShown = NO;
}

- (void)simulate:(CGFloat)dt {
    CGPoint g = [self acceleration];
    BodyLink links[] = {
        {PartHead,PartChest,12.18,270,18},
        {PartChest,PartPelvis,14.28,250,20},
        {PartChest,PartLeftElbow,14.7,210,15},
        {PartChest,PartRightElbow,14.7,210,15},
        {PartLeftElbow,PartLeftHand,12.2,250,18},
        {PartRightElbow,PartRightHand,12.2,250,18},
        {PartPelvis,PartLeftKnee,13.02,190,14},
        {PartPelvis,PartRightKnee,13.02,190,14},
        {PartLeftKnee,PartLeftFoot,11.76,220,16},
        {PartRightKnee,PartRightFoot,11.76,220,16},
        {PartLeftElbow,PartRightElbow,18.06,65,8},
        {PartLeftKnee,PartRightKnee,10.08,55,7}
    };
    NSInteger linkCount = sizeof(links)/sizeof(links[0]);

    [self applyGrip:YES dt:dt];
    [self applyGrip:NO dt:dt];

    for (NSInteger i = 0; i < PartCount; i++) {
        BOOL fixedLeftHand = (i == PartLeftHand && _leftAttached);
        BOOL fixedRightHand = (i == PartRightHand && _rightAttached);
        if (fixedLeftHand || fixedRightHand) continue;
        BodyNode *n = &_nodes[i];
        CGPoint a = g;
        if (i == PartHead) a = SMAdd(a, CGPointMake(_rotationRate * 10.0, 0));
        n->v = SMAdd(n->v, SMMul(a, dt));
        n->v = SMMul(n->v, exp(-2.25*dt));
        n->p = SMAdd(n->p, SMMul(n->v, dt));
    }

    // Hands are hard attachment points while gripping; the rest of the body
    // swings naturally beneath them.
    if (_leftAttached) {
        _nodes[PartLeftHand].p = [self anchorForHand:YES];
        _nodes[PartLeftHand].v = CGPointZero;
    }
    if (_rightAttached) {
        _nodes[PartRightHand].p = [self anchorForHand:NO];
        _nodes[PartRightHand].v = CGPointZero;
    }

    for (NSInteger pass = 0; pass < 6; pass++) {
        for (NSInteger j = 0; j < linkCount; j++) [self applyLink:links[j] dt:dt];
        if (_leftAttached) {
            _nodes[PartLeftHand].p = [self anchorForHand:YES];
            _nodes[PartLeftHand].v = CGPointZero;
        }
        if (_rightAttached) {
            _nodes[PartRightHand].p = [self anchorForHand:NO];
            _nodes[PartRightHand].v = CGPointZero;
        }
        [self stabilizeSpine];
    }

    // Screen-edge collision: soft side bump and a floor that lets the fall finish.
    for (NSInteger i = 0; i < PartCount; i++) {
        BodyNode *n = &_nodes[i];
        if (n->p.x < 5) { n->p.x = 5; n->v.x = fabs(n->v.x)*0.35; }
        if (n->p.x > _screenWidth-5) { n->p.x = _screenWidth-5; n->v.x = -fabs(n->v.x)*0.35; }
    }

    if (!_leftAttached && !_rightAttached) [self beginFall];
    if (_nodes[PartPelvis].p.y > _screenHeight+55 ||
        _nodes[PartHead].p.y > _screenHeight+75) [self beginFall];
}

- (void)step:(CADisplayLink *)link {
    CFTimeInterval now = CACurrentMediaTime();
    CGFloat frame = (CGFloat)MIN(0.033, MAX(0.001, now-_lastFrame));
    _lastFrame = now;

    // Follow the text while the user scrolls; hold the enlarged head briefly,
    // then ease it back to normal. Eye direction still scans down the display.
    CGFloat targetFocus = now < _focusUntil ? 1.0 : 0.0;
    CGFloat focusBlend = 1.0 - exp(-frame * (targetFocus > _focusAmount ? 18.0 : 3.2));
    _focusAmount += (targetFocus - _focusAmount) * focusBlend;
    CGFloat gazePhase = fmod(now, 2.4);
    CGFloat gazeProgress = gazePhase < 1.85 ? gazePhase / 1.85 : 0.0;
    gazeProgress = gazeProgress * gazeProgress * (3.0 - 2.0 * gazeProgress);
    _gazeY = -0.12 + gazeProgress * 0.78;

    if (_fallen) {
        _fallRotation += frame*2.8;
        if (_nodes[PartPelvis].p.y < _screenHeight+100) {
            for (NSInteger i=0; i<PartCount; i++) {
                _nodes[i].v.y += 1250.0*frame;
                _nodes[i].p = SMAdd(_nodes[i].p, SMMul(_nodes[i].v, frame));
            }
        } else if (!_graveShown) {
            _graveShown = YES;
            _deaths++;
            _respawnAt = now + 1.05;
        }
        if (_graveShown && now >= _respawnAt) [self resetPerson];
    } else {
        // Fixed substeps prevent large jumps after a dropped frame.
        NSInteger steps = 4;
        CGFloat dt = frame/steps;
        for (NSInteger i=0; i<steps; i++) [self simulate:dt];
    }
    [self setNeedsDisplay];
}

- (void)drawLimbFrom:(CGPoint)a to:(CGPoint)b width:(CGFloat)width color:(UIColor *)color context:(CGContextRef)ctx {
    CGContextSetStrokeColorWithColor(ctx, color.CGColor);
    CGContextSetLineWidth(ctx, width);
    CGContextSetLineCap(ctx, kCGLineCapRound);
    CGContextMoveToPoint(ctx, a.x, a.y);
    CGContextAddLineToPoint(ctx, b.x, b.y);
    CGContextStrokePath(ctx);
}

- (void)drawPerson:(CGContextRef)ctx {
    CGPoint head=_nodes[PartHead].p, chest=_nodes[PartChest].p, pelvis=_nodes[PartPelvis].p;
    CGPoint le=_nodes[PartLeftElbow].p, re=_nodes[PartRightElbow].p;
    CGPoint lh=_nodes[PartLeftHand].p, rh=_nodes[PartRightHand].p;
    CGPoint lk=_nodes[PartLeftKnee].p, rk=_nodes[PartRightKnee].p;
    CGPoint lf=_nodes[PartLeftFoot].p, rf=_nodes[PartRightFoot].p;
    UIColor *skin=[UIColor colorWithRed:0.91 green:0.68 blue:0.49 alpha:1];
    UIColor *hoodie=[UIColor colorWithRed:0.22 green:0.48 blue:0.82 alpha:1];
    UIColor *pants=[UIColor colorWithRed:0.17 green:0.20 blue:0.27 alpha:1];

    // Arms first so the hoodie naturally covers their shoulder joints.
    [self drawLimbFrom:CGPointMake(chest.x-4.2,chest.y-2.1) to:le width:2.9 color:hoodie context:ctx];
    [self drawLimbFrom:le to:lh width:2.3 color:skin context:ctx];
    [self drawLimbFrom:CGPointMake(chest.x+4.2,chest.y-2.1) to:re width:2.9 color:hoodie context:ctx];
    [self drawLimbFrom:re to:rh width:2.3 color:skin context:ctx];

    [self drawLimbFrom:pelvis to:lk width:3.8 color:pants context:ctx];
    [self drawLimbFrom:lk to:lf width:2.9 color:pants context:ctx];
    [self drawLimbFrom:pelvis to:rk width:3.8 color:pants context:ctx];
    [self drawLimbFrom:rk to:rf width:2.9 color:pants context:ctx];

    CGRect torso=CGRectMake(chest.x-5.5, chest.y-3.4, 11, MAX(9,pelvis.y-chest.y+5.5));
    CGContextSetFillColorWithColor(ctx,hoodie.CGColor);
    UIBezierPath *torsoPath=[UIBezierPath bezierPathWithRoundedRect:torso cornerRadius:3.8];
    CGContextAddPath(ctx,torsoPath.CGPath);
    CGContextFillPath(ctx);

    // He leans into the screen: head and face grow together while focusing.
    CGFloat focusScale = 1.0 + _focusAmount * 1.10;
    CGContextSaveGState(ctx);
    CGContextTranslateCTM(ctx, head.x, head.y);
    CGContextScaleCTM(ctx, focusScale, focusScale);
    CGContextTranslateCTM(ctx, -head.x, -head.y);

    CGContextSetFillColorWithColor(ctx,skin.CGColor);
    CGContextFillEllipseInRect(ctx,CGRectMake(head.x-4.2,head.y-4.2,8.4,8.4));

    // Focused reading eyes with a gentle downward eye movement.
    CGContextSetFillColorWithColor(ctx,UIColor.whiteColor.CGColor);
    CGContextFillEllipseInRect(ctx,CGRectMake(head.x-2.05,head.y-1.15,1.65,1.45));
    CGContextFillEllipseInRect(ctx,CGRectMake(head.x+0.40,head.y-1.15,1.65,1.45));
    CGContextSetFillColorWithColor(ctx,UIColor.blackColor.CGColor);
    CGFloat pupilY = head.y - 0.62 + _gazeY;
    CGContextFillEllipseInRect(ctx,CGRectMake(head.x-1.43,pupilY,0.68,0.78));
    CGContextFillEllipseInRect(ctx,CGRectMake(head.x+1.02,pupilY,0.68,0.78));

    // Thin round glasses; the tiny bridge and temples keep them readable at this scale.
    CGContextSetStrokeColorWithColor(ctx,[UIColor colorWithWhite:0.12 alpha:1].CGColor);
    CGContextSetLineWidth(ctx,0.42);
    CGContextStrokeEllipseInRect(ctx,CGRectMake(head.x-2.35,head.y-1.55,2.25,2.05));
    CGContextStrokeEllipseInRect(ctx,CGRectMake(head.x+0.10,head.y-1.55,2.25,2.05));
    CGContextMoveToPoint(ctx,head.x-0.10,head.y-0.72);
    CGContextAddLineToPoint(ctx,head.x+0.10,head.y-0.72);
    CGContextMoveToPoint(ctx,head.x-2.35,head.y-0.75);
    CGContextAddLineToPoint(ctx,head.x-2.75,head.y-0.95);
    CGContextMoveToPoint(ctx,head.x+2.35,head.y-0.75);
    CGContextAddLineToPoint(ctx,head.x+2.75,head.y-0.95);
    CGContextStrokePath(ctx);

    // Slightly lowered brows and a tiny mouth make him look concentrated.
    CGContextSetLineWidth(ctx,0.38);
    CGContextMoveToPoint(ctx,head.x-2.0,head.y-1.95);
    CGContextAddLineToPoint(ctx,head.x-0.55,head.y-1.72);
    CGContextMoveToPoint(ctx,head.x+0.55,head.y-1.72);
    CGContextAddLineToPoint(ctx,head.x+2.0,head.y-1.95);
    CGContextMoveToPoint(ctx,head.x-0.65,head.y+1.75);
    CGContextAddQuadCurveToPoint(ctx,head.x,head.y+2.0,head.x+0.65,head.y+1.75);
    CGContextStrokePath(ctx);
    CGContextRestoreGState(ctx);

    // Hands gripping the lower corners of the Dynamic Island.
    CGContextSetFillColorWithColor(ctx,skin.CGColor);
    CGContextFillEllipseInRect(ctx,CGRectMake(lh.x-1.7,lh.y-1.7,3.4,3.4));
    CGContextFillEllipseInRect(ctx,CGRectMake(rh.x-1.7,rh.y-1.7,3.4,3.4));
    [self drawLimbFrom:CGPointMake(lf.x-1.7,lf.y+0.8) to:CGPointMake(lf.x+2.9,lf.y+0.8) width:1.7 color:pants context:ctx];
    [self drawLimbFrom:CGPointMake(rf.x-2.9,rf.y+0.8) to:CGPointMake(rf.x+1.7,rf.y+0.8) width:1.7 color:pants context:ctx];
}

- (void)drawGrave:(CGContextRef)ctx {
    CGFloat cx=CGRectGetMidX(self.bounds), y=_screenHeight-74;
    CGRect stone=CGRectMake(cx-17,y-28,34,39);
    CGContextSetFillColorWithColor(ctx,[UIColor colorWithWhite:0.57 alpha:1].CGColor);
    UIBezierPath *stonePath=[UIBezierPath bezierPathWithRoundedRect:stone cornerRadius:15];
    CGContextAddPath(ctx,stonePath.CGPath);
    CGContextFillPath(ctx);
    CGContextSetFillColorWithColor(ctx,[UIColor colorWithWhite:0.22 alpha:1].CGColor);
    NSDictionary *attrs=@{NSFontAttributeName:[UIFont boldSystemFontOfSize:15],
                          NSForegroundColorAttributeName:UIColor.whiteColor};
    [@"RIP" drawAtPoint:CGPointMake(cx-11,y-15) withAttributes:attrs];
    CGContextSetStrokeColorWithColor(ctx,[UIColor colorWithWhite:0.26 alpha:1].CGColor);
    CGContextSetLineWidth(ctx,2);
    CGContextMoveToPoint(ctx,cx-31,y+12); CGContextAddLineToPoint(ctx,cx+31,y+12);
    CGContextStrokePath(ctx);
}

- (void)drawRect:(CGRect)rect {
    CGContextRef ctx=UIGraphicsGetCurrentContext();
    if (!ctx) return;
    if (_graveShown) {
        [self drawGrave:ctx];
        return;
    }
    [self drawPerson:ctx];
    if (_fallen) {
        CGContextSetFillColorWithColor(ctx,[UIColor colorWithWhite:1 alpha:0.72].CGColor);
        NSDictionary *attrs=@{NSFontAttributeName:[UIFont systemFontOfSize:11 weight:UIFontWeightMedium],
                              NSForegroundColorAttributeName:[UIColor colorWithWhite:1 alpha:0.85]};
        [[NSString stringWithFormat:@"Next climber  •  %ld", (long)(_deaths+1)]
            drawAtPoint:CGPointMake(CGRectGetMidX(self.bounds)-43, _screenHeight-34) withAttributes:attrs];
    }
}
@end

static SnowmanWindow *gSnowmanWindow;
static SnowmanView *gSnowmanView;

%hook UIApplication
- (void)sendEvent:(UIEvent *)event {
    static UITouch *trackedTouch = nil;
    static CGPoint previousPoint = {0,0};
    NSSet<UITouch *> *touches = event.allTouches;
    for (UITouch *touch in touches) {
        if (touch.phase == UITouchPhaseBegan) {
            trackedTouch = touch;
            previousPoint = [touch locationInView:nil];
        } else if (touch == trackedTouch && touch.phase == UITouchPhaseMoved) {
            CGPoint point = [touch locationInView:nil];
            CGFloat dx = point.x - previousPoint.x;
            CGFloat dy = point.y - previousPoint.y;
            if (fabs(dy) > 9.0 && fabs(dy) > fabs(dx) * 1.15 && gSnowmanView) {
                [gSnowmanView handleReadingSwipe:dy];
            }
            previousPoint = point;
        } else if (touch == trackedTouch &&
                   (touch.phase == UITouchPhaseEnded || touch.phase == UITouchPhaseCancelled)) {
            trackedTouch = nil;
        }
    }
    %orig;
}
%end

static SnowmanWindow *gSnowmanWindow;
static SnowmanView *gSnowmanView;

static void SnowmanInstallWindow(void) {
    if (gSnowmanWindow) return;
    UIWindowScene *activeScene=nil;
    for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
        if ([scene isKindOfClass:UIWindowScene.class] &&
            scene.activationState==UISceneActivationStateForegroundActive) {
            activeScene=(UIWindowScene *)scene;
            break;
        }
    }
    if (!activeScene) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(0.5*NSEC_PER_SEC)),
                       dispatch_get_main_queue(),^{ SnowmanInstallWindow(); });
        return;
    }
    CGRect frame=activeScene.coordinateSpace.bounds;
    SnowmanWindow *window=[[SnowmanWindow alloc] initWithWindowScene:activeScene];
    window.frame=frame;
    UIViewController *controller=[UIViewController new];
    SnowmanView *view=[[SnowmanView alloc] initWithFrame:frame];
    controller.view=view;
    window.rootViewController=controller;
    window.windowLevel=UIWindowLevelAlert+1;
    window.backgroundColor=UIColor.clearColor;
    window.opaque=NO;
    window.hidden=NO;
    gSnowmanWindow=window;
    gSnowmanView=view;
    [view start];
    NSLog(@"[Snowman] Gravity climber attached below Dynamic Island");
}

%ctor {
    @autoreleasepool {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(1.0*NSEC_PER_SEC)),
                       dispatch_get_main_queue(),^{ SnowmanInstallWindow(); });
    }
}
