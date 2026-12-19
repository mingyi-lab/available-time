#import "TimeUI.h"
#import <Carbon/Carbon.h>
#import <QuartzCore/QuartzCore.h>

NSColor *ATAccent(void) { return [NSColor colorWithSRGBRed:0.31 green:0.57 blue:0.49 alpha:1]; }
@implementation ATCanvas
- (BOOL)isFlipped { return YES; }
@end
@implementation ATPanel
- (BOOL)canBecomeKeyWindow { return self.acceptsKeyboard; }
- (BOOL)canBecomeMainWindow { return NO; }
@end

static const NSTimeInterval ATReminderDuration=8;

@interface ATReminderView : ATCanvas
@property(copy) NSString *caption;
@property(copy) NSString *timeText;
@property BOOL showsClock;
@property BOOL eyeBreak;
@end

@implementation ATReminderView
- (BOOL)isAccessibilityElement { return YES; }
- (NSString *)accessibilityRole { return NSAccessibilityStaticTextRole; }
- (NSString *)accessibilityLabel {
    NSString *time=[NSString stringWithFormat:@"%@，%@",self.caption,self.timeText];
    return self.eyeBreak ? [@"让眼睛休息一下，" stringByAppendingString:time] : time;
}

- (void)drawRect:(NSRect)dirtyRect {
    NSRect bounds=self.bounds;
    BOOL seconds=[self.timeText containsString:@":"];
    BOOL minutes=[self.timeText hasSuffix:@" 分钟"];
    CGFloat size=minutes ? MIN(NSWidth(bounds)*0.20,NSHeight(bounds)*0.31)
                         : MIN(NSWidth(bounds)*(seconds ? 0.16 : 0.175),NSHeight(bounds)*0.27);
    NSFont *base=[NSFont monospacedDigitSystemFontOfSize:size weight:NSFontWeightLight];
    NSFontDescriptor *rounded=[base.fontDescriptor fontDescriptorWithDesign:NSFontDescriptorSystemDesignRounded];
    NSFont *digits=rounded ? [NSFont fontWithDescriptor:rounded size:size] : base;
    NSColor *timeColor=self.showsClock ? [NSColor colorWithSRGBRed:1 green:0.55 blue:0.55 alpha:0.68]
                                       : [NSColor colorWithSRGBRed:1 green:0.70 blue:0.39 alpha:0.68];
    NSColor *captionColor=self.showsClock ? [NSColor colorWithSRGBRed:1 green:0.46 blue:0.47 alpha:0.84]
                                          : [NSColor colorWithSRGBRed:1 green:0.64 blue:0.28 alpha:0.84];
    NSShadow *shadow=[NSShadow new];
    shadow.shadowColor=self.showsClock ? [NSColor colorWithSRGBRed:0.36 green:0.06 blue:0.08 alpha:0.30]
                                       : [NSColor colorWithSRGBRed:0.36 green:0.15 blue:0.03 alpha:0.30];
    shadow.shadowBlurRadius=MAX(2,size*0.021);
    shadow.shadowOffset=NSMakeSize(0,-size*0.006);
    if (self.eyeBreak) {
        CGFloat titleSize=MIN(NSWidth(bounds)*0.078,NSHeight(bounds)*0.13);
        CGFloat detailSize=titleSize*0.37;
        NSDictionary *titleStyle=@{NSFontAttributeName:[NSFont systemFontOfSize:titleSize weight:NSFontWeightMedium],
            NSForegroundColorAttributeName:captionColor,NSKernAttributeName:@(titleSize*0.045),NSShadowAttributeName:shadow};
        NSDictionary *detailStyle=@{NSFontAttributeName:[NSFont monospacedDigitSystemFontOfSize:detailSize weight:NSFontWeightMedium],
            NSForegroundColorAttributeName:timeColor,NSShadowAttributeName:shadow};
        NSString *title=@"让眼睛休息一下";
        NSString *detail=[NSString stringWithFormat:@"%@  %@",self.caption,self.timeText];
        NSSize a=[title sizeWithAttributes:titleStyle],b=[detail sizeWithAttributes:detailStyle];
        CGFloat gap=titleSize*0.24,top=NSMidY(bounds)-(a.height+gap+b.height)/2;
        [title drawAtPoint:NSMakePoint(NSMidX(bounds)-a.width/2,top) withAttributes:titleStyle];
        [detail drawAtPoint:NSMakePoint(NSMidX(bounds)-b.width/2,top+a.height+gap) withAttributes:detailStyle];
        return;
    }
    NSMutableAttributedString *numbers=[[NSMutableAttributedString alloc] initWithString:self.timeText
        attributes:@{NSFontAttributeName:digits,NSForegroundColorAttributeName:timeColor,NSShadowAttributeName:shadow}];
    if (!seconds) {
        NSRange unit=[self.timeText rangeOfString:@" "];
        if (unit.location!=NSNotFound) {
            unit.length=self.timeText.length-unit.location;
            [numbers addAttributes:@{NSFontAttributeName:[NSFont systemFontOfSize:size*0.23 weight:NSFontWeightMedium],
                                     NSBaselineOffsetAttributeName:@(size*0.024)} range:unit];
        }
    }
    CGFloat labelSize=MIN(30,size*0.115);
    NSDictionary *label=@{NSFontAttributeName:[NSFont systemFontOfSize:labelSize weight:NSFontWeightMedium],
        NSForegroundColorAttributeName:captionColor,
        NSKernAttributeName:@(labelSize*0.15), NSShadowAttributeName:shadow};
    NSSize captionSize=[self.caption sizeWithAttributes:label];
    CGFloat width=numbers.size.width;
    CGFloat gap=size*0.14;
    CGFloat top=NSMidY(bounds)-(captionSize.height+gap+digits.capHeight)/2;
    CGFloat numberTop=top+captionSize.height+gap-(digits.ascender-digits.capHeight);
    [self.caption drawAtPoint:NSMakePoint(NSMidX(bounds)-captionSize.width/2,top) withAttributes:label];
    [numbers drawAtPoint:NSMakePoint(NSMidX(bounds)-width/2,numberTop)];
}
@end

@interface ATReminderController ()
@property NSArray<ATPanel *> *windows;
@property NSTimer *dismissTimer;
@property NSInteger lastButton;
@property NSInteger presses;
@property NSTimeInterval lastPressTime;
@end

// Mouse buttons are nonnegative. A space press starts its own sequence.
static const NSInteger ATSpaceButton=-1;

static CGEventRef ATObserveKeyDown(CGEventTapProxy proxy, CGEventType type, CGEventRef event, void *context) {
    if (type==kCGEventKeyDown) {
        ATReminderController *reminder=(__bridge ATReminderController *)context;
        [reminder handleKeyDown:[NSEvent eventWithCGEvent:event]];
    }
    return event;
}

@implementation ATReminderController {
    CFMachPortRef _keyTap;
}

- (void)startObservingSpace {
    if (!CGPreflightListenEventAccess()) return;
    _keyTap=CGEventTapCreate(kCGSessionEventTap,kCGTailAppendEventTap,kCGEventTapOptionListenOnly,
                             CGEventMaskBit(kCGEventKeyDown),ATObserveKeyDown,(__bridge void *)self);
    if (!_keyTap) return;
    CFRunLoopSourceRef source=CFMachPortCreateRunLoopSource(NULL,_keyTap,0);
    CFRunLoopAddSource(CFRunLoopGetMain(),source,kCFRunLoopCommonModes);
    CFRelease(source);
}

- (void)presentDay:(ATDay *)day reason:(NSString *)reason eyeBreak:(BOOL)eyeBreak persistent:(BOOL)persistent {
    [self hide];
    NSString *timeText=day.reminderTime;
    NSString *caption=@"今日剩余时间";
    if (!day.active) caption=@"当前时间";
    else if ([reason isEqualToString:@"returned"]) caption=@"欢迎回来 · 今日剩余";
    else if ([reason isEqualToString:@"preparation"] || (day.preparing && [reason isEqualToString:@"preview"])) {
        caption=@"睡前准备";
    }

    NSMutableArray<ATPanel *> *windows=[NSMutableArray new];
    for (NSScreen *screen in NSScreen.screens) {
        NSRect frame=screen.frame;
        ATPanel *panel=[[ATPanel alloc] initWithContentRect:frame
            styleMask:NSWindowStyleMaskBorderless|NSWindowStyleMaskNonactivatingPanel backing:NSBackingStoreBuffered defer:NO];
        panel.title=@"余时全屏提示";
        panel.opaque=NO;
        panel.backgroundColor=NSColor.clearColor;
        panel.hasShadow=NO;
        panel.ignoresMouseEvents=YES;
        panel.hidesOnDeactivate=NO;
        panel.releasedWhenClosed=NO;
        panel.level=NSStatusWindowLevel;
        panel.collectionBehavior=NSWindowCollectionBehaviorCanJoinAllSpaces|NSWindowCollectionBehaviorStationary|
            NSWindowCollectionBehaviorFullScreenAuxiliary|NSWindowCollectionBehaviorIgnoresCycle|NSWindowCollectionBehaviorCanJoinAllApplications;
        ATReminderView *view=[[ATReminderView alloc] initWithFrame:NSMakeRect(0,0,NSWidth(frame),NSHeight(frame))];
        view.caption=caption;
        view.timeText=timeText;
        view.showsClock=!day.active;
        view.eyeBreak=eyeBreak;
        view.wantsLayer=YES;
        panel.contentView=view;
        [panel setFrame:frame display:NO];
        [windows addObject:panel];
    }
    self.windows=windows;
    if (!windows.count) return;
    _persistent=persistent;
    if (persistent) {
        for (ATPanel *panel in windows) {
            [panel orderFrontRegardless];
            // Redraw once after AppKit has committed the window's first backing surface.
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW,NSEC_PER_SEC/20),dispatch_get_main_queue(), ^{
                panel.contentView.needsDisplay=YES;
            });
        }
        return;
    }

    CAKeyframeAnimation *fade=nil;
    if (!NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion) {
        fade=[CAKeyframeAnimation animationWithKeyPath:@"opacity"];
        fade.duration=ATReminderDuration;
        fade.values=@[@0,@1,@1,@0];
        fade.keyTimes=@[@0,@(0.22/ATReminderDuration),@(1-0.28/ATReminderDuration),@1];
        fade.timingFunctions=@[[CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseOut],
            [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionLinear],
            [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseIn]];
        fade.fillMode=kCAFillModeBoth;
        fade.removedOnCompletion=NO;
    }
    for (ATPanel *panel in windows) {
        if (fade) [panel.contentView.layer addAnimation:fade forKey:@"reminderFade"];
        [panel orderFrontRegardless];
    }
    [self startObservingSpace];
    __weak ATReminderController *weakSelf=self;
    self.dismissTimer=[NSTimer timerWithTimeInterval:ATReminderDuration repeats:NO block:^(NSTimer *timer) {
        [weakSelf hide];
    }];
    [NSRunLoop.mainRunLoop addTimer:self.dismissTimer forMode:NSRunLoopCommonModes];
}

- (void)showDay:(ATDay *)day reason:(NSString *)reason eyeBreak:(BOOL)eyeBreak {
    if (!self.persistent) [self presentDay:day reason:reason eyeBreak:eyeBreak persistent:NO];
}

- (void)updateForDay:(ATDay *)day suspended:(BOOL)suspended {
    if (suspended || (self.persistent && !day.persistentClock)) {
        [self hide];
        return;
    }
    if (day.persistentClock) {
        NSArray<NSScreen *> *screens=NSScreen.screens;
        BOOL reuse=self.persistent && self.windows.count==screens.count;
        for (NSUInteger i=0;reuse && i<screens.count;i++) {
            ATPanel *panel=self.windows[i];
            reuse=panel.visible && NSEqualRects(panel.frame,screens[i].frame);
        }
        if (!reuse) {
            [self presentDay:day reason:@"afterBedtime" eyeBreak:NO persistent:YES];
            return;
        }
    }
    ATReminderView *first=(ATReminderView *)self.windows.firstObject.contentView;
    if (!first) return;
    if (first.showsClock==day.active) { [self hide]; return; }
    NSString *text=day.reminderTime;
    if ([first.timeText isEqualToString:text]) return;
    for (ATPanel *panel in self.windows) {
        ATReminderView *view=(ATReminderView *)panel.contentView;
        view.timeText=text;
        view.needsDisplay=YES;
    }
}

- (void)recordButton:(NSInteger)button at:(NSTimeInterval)time {
    if (self.persistent || !self.windows.count) return;
    NSTimeInterval gap=time-self.lastPressTime;
    BOOL consecutive=self.lastButton==button && gap>=0 && gap<=NSEvent.doubleClickInterval;
    self.presses=consecutive ? self.presses+1 : 1;
    self.lastButton=button;
    self.lastPressTime=time;
    if (self.presses==3) [self hide];
}

- (void)handleMouseDown:(NSEvent *)event {
    [self recordButton:event.buttonNumber at:event.timestamp];
}

- (void)handleKeyDown:(NSEvent *)event {
    NSEventModifierFlags modifiers=NSEventModifierFlagShift|NSEventModifierFlagControl|NSEventModifierFlagOption|
                                  NSEventModifierFlagCommand|NSEventModifierFlagFunction;
    if (event.keyCode!=kVK_Space || event.isARepeat || (event.modifierFlags & modifiers)) {
        if (self.lastButton==ATSpaceButton) self.presses=0;
        return;
    }
    [self recordButton:ATSpaceButton at:event.timestamp];
}

- (void)hide {
    if (_keyTap) {
        CFMachPortInvalidate(_keyTap);
        CFRelease(_keyTap);
        _keyTap=NULL;
    }
    _persistent=NO;
    self.presses=0;
    [self.dismissTimer invalidate];
    self.dismissTimer=nil;
    for (ATPanel *panel in self.windows) [panel close];
    self.windows=nil;
}

- (void)dealloc { [self hide]; }

- (BOOL)visible { return self.firstVisibleView!=nil; }

- (NSView *)firstVisibleView {
    for (ATPanel *panel in self.windows) if (panel.visible) return panel.contentView;
    return nil;
}

- (NSArray<NSDictionary *> *)diagnostics {
    NSMutableArray *result=[NSMutableArray new];
    for (ATPanel *panel in self.windows) {
        ATReminderView *view=(ATReminderView *)panel.contentView;
        [result addObject:@{@"display":panel.screen.deviceDescription[@"NSScreenNumber"] ?: @0,
            @"frame":NSStringFromRect(panel.frame),@"visible":@(panel.visible),@"windowNumber":@(panel.windowNumber),
            @"key":@(panel.keyWindow),@"ignoresMouse":@(panel.ignoresMouseEvents),@"persistent":@(self.persistent),
            @"caption":view.caption,@"eyeBreak":@(view.eyeBreak),(view.showsClock ? @"clock" : @"duration"):view.timeText}];
    }
    return result;
}
@end

NSTextField *ATLabel(NSView *parent, NSString *text, NSRect frame, CGFloat size, NSColor *color, NSFontWeight weight) {
    NSTextField *field=[NSTextField labelWithString:text]; field.frame=frame;
    field.font=[NSFont systemFontOfSize:size weight:weight]; field.textColor=color;
    field.lineBreakMode=NSLineBreakByWordWrapping; field.maximumNumberOfLines=0;
    [parent addSubview:field]; return field;
}
NSButton *ATButton(NSView *parent, NSString *title, NSRect frame, id target, SEL action) {
    NSButton *button=[NSButton buttonWithTitle:title target:target action:action];
    button.frame=frame; button.bezelStyle=NSBezelStyleRounded; button.font=[NSFont systemFontOfSize:12];
    [parent addSubview:button]; return button;
}
NSVisualEffectView *ATMaterial(NSSize size) {
    NSVisualEffectView *v=[[NSVisualEffectView alloc] initWithFrame:NSMakeRect(0,0,size.width,size.height)];
    v.material=NSVisualEffectMaterialPopover; v.blendingMode=NSVisualEffectBlendingModeBehindWindow;
    v.state=NSVisualEffectStateActive; v.wantsLayer=YES; v.layer.cornerRadius=18; v.layer.masksToBounds=YES;
    return v;
}
NSString *ATStatusLabel(ATDay *day) {
    return [NSString stringWithFormat:@"%@ · %@",day.statusHourLabel,day.statusPercentageLabel];
}
NSString *ATStatusDescription(ATDay *day) {
    if (day.active) return [NSString stringWithFormat:@"剩余 %@，%@",day.percentageLabel,day.durationLabel];
    if (day.restRemaining<3600) return [NSString stringWithFormat:@"剩余可休息 %@，%@后起床",day.statusPercentageLabel,day.statusHourLabel];
    NSInteger minutes=(NSInteger)ceil(day.restRemaining/60);
    return [NSString stringWithFormat:@"剩余可休息 %@，%ld 小时 %ld 分钟后起床",day.statusPercentageLabel,minutes/60,minutes%60];
}
NSImage *ATStatusImage(ATDay *day, NSAppearance *appearance) {
    NSString *label=ATStatusLabel(day);
    __block NSColor *foreground;
    [appearance performAsCurrentDrawingAppearance:^{ foreground=[NSColor.labelColor colorUsingColorSpace:NSColorSpace.sRGBColorSpace]; }];
    NSColor *energy=day.active ? [NSColor colorWithSRGBRed:1 green:149.0/255 blue:0 alpha:0.40]
        : [NSColor colorWithSRGBRed:1 green:59.0/255 blue:48.0/255 alpha:0.40];
    CGFloat fraction=day.active ? day.fraction : day.restFraction;
    NSDictionary *attributes=@{NSFontAttributeName:[NSFont monospacedDigitSystemFontOfSize:10.5 weight:NSFontWeightMedium],NSForegroundColorAttributeName:foreground};
    NSSize textSize=[label sizeWithAttributes:attributes];
    CGFloat bodyWidth=ceil(MAX(48,textSize.width+10));
    NSImage *image=[NSImage imageWithSize:NSMakeSize(bodyWidth+6,20) flipped:NO drawingHandler:^BOOL(NSRect rect) {
        NSRect body=NSMakeRect(1,2.5,bodyWidth,15);
        [[foreground colorWithAlphaComponent:0.65] setStroke];
        NSBezierPath *outline=[NSBezierPath bezierPathWithRoundedRect:body xRadius:3 yRadius:3]; outline.lineWidth=1; [outline stroke];
        [[foreground colorWithAlphaComponent:0.65] setFill];
        [[NSBezierPath bezierPathWithRoundedRect:NSMakeRect(bodyWidth+2.5,7,2,6) xRadius:1 yRadius:1] fill];
        NSRect interior=NSInsetRect(body,2,2);
        [NSGraphicsContext saveGraphicsState];
        [[NSBezierPath bezierPathWithRoundedRect:interior xRadius:1 yRadius:1] addClip];
        [energy setFill];
        NSRectFill(NSMakeRect(interior.origin.x,interior.origin.y,interior.size.width*fraction,interior.size.height));
        [NSGraphicsContext restoreGraphicsState];
        [label drawAtPoint:NSMakePoint(NSMidX(body)-textSize.width/2,10-textSize.height/2) withAttributes:attributes];
        return YES;
    }];
    image.template=NO; image.accessibilityDescription=ATStatusDescription(day); return image;
}
@implementation ATGridView
- (BOOL)isFlipped { return YES; }
- (BOOL)isAccessibilityElement { return YES; }
- (NSString *)accessibilityRole { return NSAccessibilityImageRole; }
- (NSString *)accessibilityLabel { return [NSString stringWithFormat:@"时间方格，每格30分钟，%@，亮色为剩余时间",self.day.durationLabel]; }
- (void)drawRect:(NSRect)dirty {
    CGFloat gap=5, width=(self.bounds.size.width-gap*9)/10;
    NSInteger index=0;
    for (NSDictionary *block in self.day.blocks) {
        NSRect rect=NSMakeRect((index%10)*(width+gap),(index/10)*26,width,21);
        NSBezierPath *shape=[NSBezierPath bezierPathWithRoundedRect:rect xRadius:3 yRadius:3];
        [[NSColor.labelColor colorWithAlphaComponent:0.09] setFill]; [shape fill];
        [NSGraphicsContext saveGraphicsState]; [shape addClip]; [ATAccent() setFill];
        double fraction=[block[@"fraction"] doubleValue];
        NSRectFill(NSMakeRect(NSMaxX(rect)-width*fraction,rect.origin.y,width*fraction,rect.size.height));
        [NSGraphicsContext restoreGraphicsState]; index++;
    }
}
@end

static const CGFloat ATLinePadding=10;
static const CGFloat ATFlowReach=56;
static const CFTimeInterval ATFlowDuration=1.6;
static const CGPoint ATSparkVectors[]={
    {-8,0},{-7,2},{-6,-3},{-7.5,1},{-6.5,-2.5},{1.5,3.5},
    {-7.5,-1},{-6,3.5},{-7,-2},{-6.5,2.5},{-8,0},{-5.5,-4},
    {-7,1.5},{-7.5,-0.5},{1.5,-3.5},{-6.5,-3},{-6,3},{-7.5,0.5}
};
static const CFTimeInterval ATSparkInterval=0.04;
static const CFTimeInterval ATSparkLifetime=0.20;
static const CGFloat ATSparkDistanceScale=1.0/3.0;
static const CGFloat ATSparkVerticalStretch=1.5;

static NSArray<NSNumber *> *ATColorComponents(CGColorRef color) {
    NSColor *rgb=[[NSColor colorWithCGColor:color] colorUsingColorSpace:NSColorSpace.sRGBColorSpace];
    return @[@(rgb.redComponent),@(rgb.greenComponent),@(rgb.blueComponent),@(rgb.alphaComponent)];
}

// Matching path topology lets Core Animation morph a connected liquid front.
static CGPathRef ATWaterPath(CGFloat height, NSUInteger phase, BOOL ribbon, BOOL upper) {
    CGFloat radius=height/2+1.4, half=height/2;
    CGFloat crest[]={0.35,1.2,0.55}, trough[]={0.8,0.35,1.15}, nose[]={6.0,6.7,6.3};
    phase%=3;
    CGMutablePathRef path=CGPathCreateMutable();
    if (ribbon) {
        CGFloat sign=upper ? 1 : -1;
        CGPathMoveToPoint(path,NULL,0.7,radius+sign*0.15);
        CGPathAddCurveToPoint(path,NULL,2.0,radius+sign*(half*0.4+crest[phase]*0.45),
                             4.7,radius+sign*(half*0.65+trough[phase]*0.3),
                             nose[phase]-0.4,radius+sign*0.12);
    } else {
        CGPathMoveToPoint(path,NULL,0,radius+half);
        CGPathAddCurveToPoint(path,NULL,1,radius+half,3.2,radius+half+crest[phase],5,radius+half+crest[phase]*0.55);
        CGPathAddCurveToPoint(path,NULL,6.4,radius+half+crest[phase]*0.35,nose[phase],radius+0.8,nose[phase],radius+0.1);
        CGPathAddCurveToPoint(path,NULL,nose[phase],radius-0.8,6,radius-half-trough[phase]*0.45,4.6,radius-half-trough[phase]*0.55);
        CGPathAddCurveToPoint(path,NULL,2.6,radius-half-trough[phase],1,radius-half,0,radius-half);
        CGPathCloseSubpath(path);
    }
    return path;
}

@interface ATProgressLineView : NSView
@property CALayer *track;
@property CALayer *progress;
@property CAGradientLayer *spectrum;
@property CALayer *flowBand;
@property NSArray<CAGradientLayer *> *flows;
@property CAShapeLayer *waterFront;
@property NSArray<CAShapeLayer *> *waterRibbons;
@property CGFloat lineHeight;
@property(nonatomic) BOOL red;
@property(nonatomic) BOOL resting;
@property(nonatomic) BOOL emphasized;
@property NSArray<CALayer *> *sparks;
@property(nonatomic) BOOL motionEnabled;
- (void)layoutWidth:(CGFloat)width progress:(CGFloat)progress height:(CGFloat)height scale:(CGFloat)scale;
@end

@implementation ATProgressLineView
- (instancetype)initWithFrame:(NSRect)frame {
    if ((self=[super initWithFrame:frame])) {
        self.wantsLayer=YES; self.layer.masksToBounds=YES;
        _track=[CALayer layer];
        _progress=[CALayer layer]; _progress.masksToBounds=YES;
        _spectrum=[CAGradientLayer layer]; _spectrum.opacity=0;
        NSColor *crimson=[NSColor colorWithSRGBRed:1 green:59.0/255 blue:48.0/255 alpha:1];
        NSColor *clear=[crimson colorWithAlphaComponent:0];
        _spectrum.colors=@[(id)clear.CGColor,(id)crimson.CGColor,(id)crimson.CGColor,(id)clear.CGColor];
        _spectrum.locations=@[@0,@0.35,@0.65,@1];
        _spectrum.startPoint=CGPointMake(0.44,0.5); _spectrum.endPoint=CGPointMake(0.56,0.5);
        _flowBand=[CALayer layer]; _flowBand.masksToBounds=YES;
        [self.layer addSublayer:_track]; [self.layer addSublayer:_progress];
        [_progress addSublayer:_spectrum]; [_progress addSublayer:_flowBand];
        NSMutableArray *flows=[NSMutableArray new];
        for (NSUInteger i=0;i<2;i++) {
            CAGradientLayer *flow=[CAGradientLayer layer];
            flow.startPoint=CGPointMake(0,0.5); flow.endPoint=CGPointMake(1,0.5);
            flow.locations=@[@0,@0.65,@1]; flow.opacity=0;
            [_flowBand addSublayer:flow]; [flows addObject:flow];
        }
        _flows=[flows copy];
        _waterFront=[CAShapeLayer layer]; _waterFront.opacity=0;
        [self.layer addSublayer:_waterFront];
        NSMutableArray *ribbons=[NSMutableArray new];
        for (NSUInteger i=0;i<2;i++) {
            CAShapeLayer *ribbon=[CAShapeLayer layer]; ribbon.fillColor=NULL;
            ribbon.lineWidth=0.65; ribbon.lineCap=kCALineCapRound; ribbon.opacity=0;
            [self.layer addSublayer:ribbon]; [ribbons addObject:ribbon];
        }
        _waterRibbons=[ribbons copy];
        NSMutableArray *sparks=[NSMutableArray new];
        for (NSUInteger i=0;i<sizeof(ATSparkVectors)/sizeof(ATSparkVectors[0]);i++) {
            CALayer *spark=[CALayer layer]; BOOL left=ATSparkVectors[i].x<0;
            spark.backgroundColor=[NSColor colorWithSRGBRed:1 green:left ? 0.43 : 0.72 blue:left ? 0.03 : 0.2 alpha:1].CGColor;
            spark.opacity=0; spark.shadowColor=[NSColor colorWithSRGBRed:1 green:0.43 blue:0.03 alpha:1].CGColor;
            spark.shadowRadius=0.35; spark.shadowOpacity=0.3; spark.shadowOffset=CGSizeZero;
            [self.layer addSublayer:spark]; [sparks addObject:spark];
        }
        _sparks=[sparks copy]; self.red=NO;
    }
    return self;
}
- (void)setResting:(BOOL)resting {
    if (_resting==resting) return;
    self.motionEnabled=NO; _resting=resting;
}
- (void)setEmphasized:(BOOL)emphasized {
    if (_emphasized==emphasized) return;
    // Rebuild running animations only when crossing the resource threshold.
    self.motionEnabled=NO; _emphasized=emphasized;
    self.spectrum.opacity=emphasized ? 1 : 0;
}
- (void)setRed:(BOOL)red {
    if (_red==red && self.progress.backgroundColor) return;
    _red=red;
    NSColor *base=red ? [NSColor colorWithSRGBRed:1 green:59.0/255 blue:48.0/255 alpha:1]
        : [NSColor colorWithSRGBRed:1 green:149.0/255 blue:0 alpha:1];
    NSColor *light=red ? [NSColor colorWithSRGBRed:1 green:0.65 blue:0.58 alpha:1]
        : [NSColor colorWithSRGBRed:1 green:0.84 blue:0.4 alpha:1];
    self.track.backgroundColor=[base colorWithAlphaComponent:0.12].CGColor;
    self.progress.backgroundColor=base.CGColor; self.waterFront.fillColor=base.CGColor;
    for (CAGradientLayer *flow in self.flows)
        flow.colors=@[(id)[light colorWithAlphaComponent:0].CGColor,(id)light.CGColor,(id)[light colorWithAlphaComponent:0].CGColor];
    for (CAShapeLayer *ribbon in self.waterRibbons) ribbon.strokeColor=light.CGColor;
}
- (void)layoutWidth:(CGFloat)width progress:(CGFloat)progress height:(CGFloat)height scale:(CGFloat)scale {
    if (self.lineHeight!=height) self.motionEnabled=NO;
    self.lineHeight=height;
    self.track.frame=CGRectMake(0,ATLinePadding,width,height);
    CGFloat origin=self.resting ? width-progress : 0;
    self.progress.frame=CGRectMake(origin,ATLinePadding,progress,height);
    self.spectrum.frame=self.progress.bounds;
    // Keep the first four points static even when the day's progress is still tiny.
    CGFloat flowStart=MAX(4,progress-ATFlowReach);
    self.flowBand.frame=CGRectMake(flowStart,0,MAX(0,progress-flowStart),height);
    for (CAGradientLayer *flow in self.flows) { flow.frame=CGRectMake(0,0,16,height); flow.contentsScale=scale; }
    CGFloat radius=height/2+1.4;
    CGRect frontFrame=CGRectMake(origin+progress-4,ATLinePadding+height/2-radius,7,radius*2);
    self.waterFront.frame=frontFrame;
    CGPathRef path=ATWaterPath(height,0,NO,NO); self.waterFront.path=path; CGPathRelease(path);
    for (NSUInteger i=0;i<self.waterRibbons.count;i++) {
        CAShapeLayer *ribbon=self.waterRibbons[i]; ribbon.frame=frontFrame;
        ribbon.lineWidth=self.emphasized ? 0.95 : 0.65;
        path=ATWaterPath(height,0,YES,i==0); ribbon.path=path; CGPathRelease(path); ribbon.contentsScale=scale;
    }
    for (NSUInteger i=0;i<self.sparks.count;i++) {
        CALayer *spark=self.sparks[i]; BOOL left=ATSparkVectors[i].x<0;
        CGFloat length=left ? 3.6 : 2.8, thickness=left ? 1.6 : 1.4;
        spark.bounds=CGRectMake(0,0,length,thickness); spark.position=CGPointMake(origin,ATLinePadding+height/2);
        spark.transform=CATransform3DMakeRotation(atan2(ATSparkVectors[i].y*ATSparkVerticalStretch,ATSparkVectors[i].x),0,0,1);
        spark.cornerRadius=thickness/2; spark.contentsScale=scale;
    }
    for (CALayer *layer in @[self.track,self.progress,self.spectrum,self.flowBand,self.waterFront]) layer.contentsScale=scale;
}
- (void)setMotionEnabled:(BOOL)enabled {
    if (_motionEnabled==enabled) return;
    _motionEnabled=enabled;
    if (!enabled) {
        [CATransaction begin]; [CATransaction setDisableActions:YES];
        [self.layer removeAnimationForKey:@"wholeLinePulse"]; self.layer.opacity=1;
        for (CALayer *flow in self.flows) [flow removeAllAnimations];
        [self.spectrum removeAllAnimations]; self.spectrum.opacity=self.emphasized ? 1 : 0;
        [self.waterFront removeAllAnimations]; self.waterFront.opacity=0;
        for (CALayer *ribbon in self.waterRibbons) [ribbon removeAllAnimations];
        for (CALayer *spark in self.sparks) [spark removeAllAnimations];
        [CATransaction commit];
        return;
    }
    CFTimeInterval start=CACurrentMediaTime();
    if (self.resting) {
        // Every spark starts visibly at the edge; overlapping flights stay close and mostly leftward.
        for (NSUInteger i=0;i<self.sparks.count;i++) {
            NSArray *times=@[@0,@0.12,@0.40,@0.70,@1];
            CGPoint vector=CGPointMake(ATSparkVectors[i].x*ATSparkDistanceScale,ATSparkVectors[i].y*ATSparkDistanceScale*ATSparkVerticalStretch);
            CAKeyframeAnimation *x=[CAKeyframeAnimation animationWithKeyPath:@"transform.translation.x"];
            x.values=@[@0,@(vector.x*0.12),@(vector.x*0.55),@(vector.x*0.85),@(vector.x)]; x.keyTimes=times; x.duration=ATSparkLifetime;
            CAKeyframeAnimation *y=[CAKeyframeAnimation animationWithKeyPath:@"transform.translation.y"];
            y.values=@[@0,@(vector.y*0.12),@(vector.y*0.55),@(vector.y*0.85),@(vector.y)]; y.keyTimes=times; y.duration=ATSparkLifetime;
            CAKeyframeAnimation *light=[CAKeyframeAnimation animationWithKeyPath:@"opacity"];
            light.values=@[@1,@1,@1,@0.75,@0]; light.keyTimes=times; light.duration=ATSparkLifetime;
            CAAnimationGroup *spark=[CAAnimationGroup animation]; spark.animations=@[x,y,light];
            spark.duration=self.sparks.count*ATSparkInterval; spark.repeatCount=HUGE_VALF; spark.preferredFrameRateRange=CAFrameRateRangeMake(15,30,30);
            spark.beginTime=[self.sparks[i] convertTime:start fromLayer:nil]-i*ATSparkInterval;
            [self.sparks[i] addAnimation:spark forKey:@"edgeSpark"];
        }
        return;
    }
    CAMediaTimingFunction *ease=[CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
    if (self.emphasized) {
        // One feathered crimson band crosses the orange base; transparent ends make wrapping invisible.
        CABasicAnimation *startPoint=[CABasicAnimation animationWithKeyPath:@"startPoint"];
        startPoint.fromValue=[NSValue valueWithPoint:NSMakePoint(-0.12,0.5)]; startPoint.toValue=[NSValue valueWithPoint:NSMakePoint(1,0.5)];
        CABasicAnimation *endPoint=[CABasicAnimation animationWithKeyPath:@"endPoint"];
        endPoint.fromValue=[NSValue valueWithPoint:NSMakePoint(0,0.5)]; endPoint.toValue=[NSValue valueWithPoint:NSMakePoint(1.12,0.5)];
        CAMediaTimingFunction *linear=[CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionLinear];
        for (CAAnimation *a in @[startPoint,endPoint]) { a.duration=4; a.timingFunction=linear; }
        CAAnimationGroup *spectrum=[CAAnimationGroup animation]; spectrum.animations=@[startPoint,endPoint];
        spectrum.duration=4; spectrum.timingFunction=linear; spectrum.repeatCount=HUGE_VALF;
        spectrum.preferredFrameRateRange=CAFrameRateRangeMake(15,30,30);
        spectrum.beginTime=[self.spectrum convertTime:start fromLayer:nil];
        [self.spectrum addAnimation:spectrum forKey:@"crimsonSweep"];
    }

    CFTimeInterval flowDuration=self.emphasized ? 0.85 : ATFlowDuration;
    CFTimeInterval waterDuration=self.emphasized ? 0.55 : 0.9;
    for (NSUInteger i=0;i<self.flows.count;i++) {
        CABasicAnimation *travel=[CABasicAnimation animationWithKeyPath:@"transform.translation.x"];
        travel.fromValue=@(-16); travel.toValue=@(ATFlowReach); travel.duration=flowDuration;
        CAKeyframeAnimation *light=[CAKeyframeAnimation animationWithKeyPath:@"opacity"];
        light.values=self.emphasized ? @[@0,@0.62,@0.5,@0] : @[@0,@0.3,@0.25,@0];
        light.keyTimes=@[@0,@0.2,@0.78,@1]; light.duration=flowDuration;
        CAAnimationGroup *flow=[CAAnimationGroup animation]; flow.animations=@[travel,light];
        flow.duration=flowDuration; flow.repeatCount=HUGE_VALF; flow.preferredFrameRateRange=CAFrameRateRangeMake(15,30,30);
        flow.beginTime=[self.flows[i] convertTime:start fromLayer:nil]-i*flowDuration/2;
        [self.flows[i] addAnimation:flow forKey:@"rightwardFlow"];
    }
    NSMutableArray *paths=[NSMutableArray new];
    for (NSUInteger phase=0;phase<4;phase++) [paths addObject:CFBridgingRelease(ATWaterPath(self.lineHeight,phase%3,NO,NO))];
    CAKeyframeAnimation *surge=[CAKeyframeAnimation animationWithKeyPath:@"path"];
    surge.values=paths; surge.keyTimes=@[@0,@0.33,@0.67,@1]; surge.timingFunctions=@[ease,ease,ease];
    surge.duration=waterDuration; surge.repeatCount=HUGE_VALF; surge.preferredFrameRateRange=CAFrameRateRangeMake(15,30,30);
    surge.beginTime=[self.waterFront convertTime:start fromLayer:nil];
    self.waterFront.opacity=1; [self.waterFront addAnimation:surge forKey:@"waterSurge"];
    for (NSUInteger i=0;i<self.waterRibbons.count;i++) {
        NSMutableArray *ribbonPaths=[NSMutableArray new];
        for (NSUInteger phase=0;phase<4;phase++) [ribbonPaths addObject:CFBridgingRelease(ATWaterPath(self.lineHeight,phase%3,YES,i==0))];
        CAKeyframeAnimation *ripple=[CAKeyframeAnimation animationWithKeyPath:@"path"];
        ripple.values=ribbonPaths; ripple.keyTimes=surge.keyTimes; ripple.timingFunctions=surge.timingFunctions; ripple.duration=waterDuration;
        CAKeyframeAnimation *light=[CAKeyframeAnimation animationWithKeyPath:@"opacity"];
        light.values=self.emphasized ? @[@0.42,@0.95,@0.65,@0.42] : @[@0.25,@0.72,@0.4,@0.25];
        light.keyTimes=surge.keyTimes; light.duration=waterDuration;
        CAAnimationGroup *ribbon=[CAAnimationGroup animation]; ribbon.animations=@[ripple,light];
        ribbon.duration=waterDuration; ribbon.repeatCount=HUGE_VALF; ribbon.preferredFrameRateRange=surge.preferredFrameRateRange;
        ribbon.beginTime=[self.waterRibbons[i] convertTime:start fromLayer:nil]-i*waterDuration/2;
        [self.waterRibbons[i] addAnimation:ribbon forKey:@"waterRibbon"];
    }
}
@end

@interface ATLineController ()
@property NSMutableDictionary<NSNumber *,NSPanel *> *windows;
@end
@implementation ATLineController
- (instancetype)init { if ((self=[super init])) _windows=[NSMutableDictionary new]; return self; }
- (void)update:(ATDay *)day preferences:(NSDictionary *)p suspended:(BOOL)suspended {
    if (![p[@"topLine"] boolValue] || suspended || (!day.active && day.restDuration<=0)) { [self hide]; return; }
    NSMutableSet *ids=[NSMutableSet new];
    for (NSScreen *screen in NSScreen.screens) {
        NSNumber *identifier=screen.deviceDescription[@"NSScreenNumber"]; [ids addObject:identifier];
        NSPanel *panel=self.windows[identifier];
        if (!panel) {
            panel=[[ATPanel alloc] initWithContentRect:NSZeroRect styleMask:NSWindowStyleMaskBorderless|NSWindowStyleMaskNonactivatingPanel backing:NSBackingStoreBuffered defer:NO];
            panel.title=@"余时顶部进度线"; panel.opaque=NO; panel.backgroundColor=NSColor.clearColor; panel.hasShadow=NO;
            panel.ignoresMouseEvents=YES; panel.hidesOnDeactivate=NO; panel.releasedWhenClosed=NO;
            panel.level=NSStatusWindowLevel;
            panel.collectionBehavior=NSWindowCollectionBehaviorCanJoinAllSpaces|NSWindowCollectionBehaviorStationary|NSWindowCollectionBehaviorFullScreenAuxiliary|NSWindowCollectionBehaviorIgnoresCycle|NSWindowCollectionBehaviorCanJoinAllApplications;
            panel.contentView=[[ATProgressLineView alloc] initWithFrame:NSZeroRect]; self.windows[identifier]=panel;
        }
        CGFloat scale=screen.backingScaleFactor, height=MAX(1/scale,[p[@"thickness"] doubleValue]);
        CGFloat inset=MAX(MAX(NSStatusBar.systemStatusBar.thickness,screen.safeAreaInsets.top),NSMaxY(screen.frame)-NSMaxY(screen.visibleFrame));
        NSRect frame=NSMakeRect(screen.frame.origin.x,NSMaxY(screen.frame)-inset-height-ATLinePadding,screen.frame.size.width,height+ATLinePadding*2);
        if (!NSEqualRects(panel.frame,frame)) [panel setFrame:frame display:NO];
        BOOL resting=!day.active;
        CGFloat fraction=resting ? day.restFraction : 1-day.fraction;
        CGFloat width=round(frame.size.width*fraction*scale)/scale;
        [CATransaction begin]; [CATransaction setDisableActions:YES];
        ATProgressLineView *view=(ATProgressLineView *)panel.contentView;
        view.resting=resting; view.red=resting; view.emphasized=day.lowResource;
        [view layoutWidth:frame.size.width progress:width height:height scale:scale];
        view.motionEnabled=width>=(resting ? 1 : 8) && !NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion;
        [CATransaction commit];
        if (!panel.visible) [panel orderFrontRegardless];
    }
    for (NSNumber *identifier in self.windows.allKeys) if (![ids containsObject:identifier]) {
        ((ATProgressLineView *)self.windows[identifier].contentView).motionEnabled=NO;
        [self.windows[identifier] close]; [self.windows removeObjectForKey:identifier];
    }
}
- (void)hide {
    for (NSPanel *panel in self.windows.allValues) {
        ((ATProgressLineView *)panel.contentView).motionEnabled=NO;
        [panel orderOut:nil];
    }
}
- (NSArray<NSDictionary *> *)diagnostics {
    NSMutableArray *result=[NSMutableArray new];
    for (NSNumber *identifier in self.windows) {
        NSPanel *panel=self.windows[identifier];
        ATProgressLineView *view=(ATProgressLineView *)panel.contentView;
        NSMutableArray *flowOffsets=[NSMutableArray new], *flowOpacities=[NSMutableArray new], *flowAnimations=[NSMutableArray new];
        for (CALayer *flow in view.flows) {
            [flowOffsets addObject:@(flow.presentationLayer.transform.m41)];
            [flowOpacities addObject:@(flow.presentationLayer.opacity)];
            [flowAnimations addObject:flow.animationKeys ?: @[]];
        }
        CAShapeLayer *front=(CAShapeLayer *)view.waterFront.presentationLayer;
        CAAnimationGroup *flow=(CAAnimationGroup *)[view.flows.firstObject animationForKey:@"rightwardFlow"];
        CAKeyframeAnimation *flowLight=(CAKeyframeAnimation *)flow.animations.lastObject;
        CAAnimation *surge=[view.waterFront animationForKey:@"waterSurge"];
        CAAnimationGroup *ribbonMotion=(CAAnimationGroup *)[view.waterRibbons.firstObject animationForKey:@"waterRibbon"];
        CAKeyframeAnimation *ribbonLight=(CAKeyframeAnimation *)ribbonMotion.animations.lastObject;
        CAGradientLayer *spectrum=(CAGradientLayer *)view.spectrum.presentationLayer;
        CAAnimation *spectrumMotion=[view.spectrum animationForKey:@"crimsonSweep"];
        CAAnimation *linePulse=[view.layer animationForKey:@"wholeLinePulse"];
        NSMutableArray *ribbonOpacities=[NSMutableArray new], *ribbonAnimations=[NSMutableArray new];
        for (CAShapeLayer *ribbon in view.waterRibbons) {
            [ribbonOpacities addObject:@(ribbon.presentationLayer.opacity)];
            [ribbonAnimations addObject:ribbon.animationKeys ?: @[]];
        }
        NSMutableArray *sparkOpacities=[NSMutableArray new], *sparkAnimations=[NSMutableArray new], *sparkOffsets=[NSMutableArray new];
        for (CALayer *spark in view.sparks) {
            [sparkOpacities addObject:@(spark.presentationLayer.opacity)]; [sparkAnimations addObject:spark.animationKeys ?: @[]];
            CATransform3D transform=spark.presentationLayer.transform; [sparkOffsets addObject:@[@(transform.m41),@(transform.m42)]];
        }
        [result addObject:@{@"display":identifier,@"visible":@(panel.visible),@"ignoresMouse":@(panel.ignoresMouseEvents),
            @"frame":NSStringFromRect(panel.frame),@"progressFrame":NSStringFromRect(view.progress.frame),
            @"progressFraction":@(view.bounds.size.width>0 ? view.progress.bounds.size.width/view.bounds.size.width : 0),
            @"direction":view.resting ? @"left-to-right-consumption" : @"left-to-right-growth",@"resting":@(view.resting),@"flowBandFrame":NSStringFromRect(view.flowBand.frame),
            @"red":@(view.red),@"lineColor":ATColorComponents(view.progress.backgroundColor),
            @"linePulseDuration":@(linePulse.duration),@"linePulseStart":@(linePulse.beginTime),
            @"lineOpacity":@(view.layer.presentationLayer.opacity),@"lineModelOpacity":@(view.layer.opacity),
            @"spectrumAnimations":view.spectrum.animationKeys ?: @[],@"spectrumVisible":@(view.spectrum.opacity>0),
            @"spectrumOpacity":@(spectrum.opacity),@"spectrumStart":NSStringFromPoint(spectrum.startPoint),
            @"spectrumEnd":NSStringFromPoint(spectrum.endPoint),@"spectrumDuration":@(spectrumMotion.duration),
            @"spectrumFrame":NSStringFromRect(view.spectrum.frame),@"spectrumAnimationStart":@(spectrumMotion.beginTime),
            @"emphasized":@(view.emphasized),@"flowDuration":@(flow.duration),@"waterDuration":@(surge.duration),
            @"flowPeakOpacity":[flowLight.values valueForKeyPath:@"@max.self"] ?: @0,
            @"ribbonPeakOpacity":[ribbonLight.values valueForKeyPath:@"@max.self"] ?: @0,
            @"ribbonWidth":@(view.waterRibbons.firstObject.lineWidth),@"waterAnimationStart":@(surge.beginTime),
            @"waterColor":ATColorComponents(view.waterFront.fillColor),@"ribbonColor":ATColorComponents(view.waterRibbons.firstObject.strokeColor),
            @"motionEnabled":@(view.motionEnabled),@"reduceMotion":@(NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion),
            @"flowOffsets":flowOffsets,@"flowOpacities":flowOpacities,@"flowAnimations":flowAnimations,
            @"waterFrame":NSStringFromRect(view.waterFront.frame),@"waterOpacity":@(front.opacity),
            @"waterPathBounds":NSStringFromRect(front.path ? CGPathGetBoundingBox(front.path) : CGRectZero),
            @"sparkOpacities":sparkOpacities,@"sparkAnimations":sparkAnimations,@"sparkOffsets":sparkOffsets,
            @"sparkOrigin":NSStringFromPoint(view.sparks.firstObject.position),
            @"waterAnimations":view.waterFront.animationKeys ?: @[],@"ribbonOpacities":ribbonOpacities,@"ribbonAnimations":ribbonAnimations}];
    }
    return result;
}
@end

void ATMakeIcon(NSString *destination) {
    NSImage *image=[NSImage imageWithSize:NSMakeSize(512,512) flipped:NO drawingHandler:^BOOL(NSRect rect) {
        [[NSColor colorWithSRGBRed:0.17 green:0.36 blue:0.31 alpha:1] setFill];
        [[NSBezierPath bezierPathWithRoundedRect:NSMakeRect(30,30,452,452) xRadius:102 yRadius:102] fill];
        [[NSColor.whiteColor colorWithAlphaComponent:0.9] setStroke];
        NSBezierPath *body=[NSBezierPath bezierPathWithRoundedRect:NSMakeRect(115,175,265,162) xRadius:28 yRadius:28]; body.lineWidth=14; [body stroke];
        [NSColor.whiteColor setFill]; [[NSBezierPath bezierPathWithRoundedRect:NSMakeRect(396,225,14,62) xRadius:7 yRadius:7] fill];
        [[NSColor colorWithSRGBRed:0.72 green:0.88 blue:0.78 alpha:1] setFill];
        for (NSInteger x=224;x<=314;x+=45) [[NSBezierPath bezierPathWithRoundedRect:NSMakeRect(x,199,32,114) xRadius:8 yRadius:8] fill];
        return YES;
    }];
    NSBitmapImageRep *rep=[NSBitmapImageRep imageRepWithData:image.TIFFRepresentation];
    [[rep representationUsingType:NSBitmapImageFileTypePNG properties:@{}] writeToFile:destination atomically:YES];
}
