#import "TimeUI.h"
#import <Carbon/Carbon.h>
#import <QuartzCore/QuartzCore.h>
#include <math.h>
static NSInteger checks=0;
static void check(BOOL ok, NSString *label) { checks++; if (!ok) { fprintf(stderr,"FAIL: %s\n",label.UTF8String); exit(1); } }
static BOOL empty(NSArray *groups) { for (NSArray *a in groups) if (a.count) return NO; return YES; }
static void statusImageTests(NSDictionary *prefs, NSCalendar *cal, NSString *output) {
    NSArray *themes=@[@[@"light",NSAppearanceNameAqua],@[@"dark",NSAppearanceNameDarkAqua]];
    for (NSArray *theme in themes) for (NSNumber *resting in @[@NO,@YES]) {
        BOOL rest=resting.boolValue, dark=[theme[0] isEqual:@"dark"];
        NSString *clock=rest ? @"03:30" : @"18:30";
        NSDate *date=[[NSISO8601DateFormatter new] dateFromString:[NSString stringWithFormat:@"2026-10-25T%@:00+08:00",clock]];
        ATDay *day=[ATDay at:date preferences:prefs calendar:cal];
        NSAppearance *appearance=[NSAppearance appearanceNamed:theme[1]];
        NSImage *image=ATStatusImage(day,appearance);
        check(!image.template,@"battery retains its fill color");
        NSBitmapImageRep *raw=[NSBitmapImageRep imageRepWithData:image.TIFFRepresentation];
        NSInteger textPixels=0, energyPixels=0;
        for (NSInteger y=0;y<raw.pixelsHigh;y++) for (NSInteger x=0;x<raw.pixelsWide;x++) {
            NSColor *c=[[raw colorAtX:x y:y] colorUsingColorSpace:NSColorSpace.sRGBColorSpace];
            double r=c.redComponent,g=c.greenComponent,b=c.blueComponent,a=c.alphaComponent;
            if (a>0.8 && fabs(r-g)<0.02 && fabs(g-b)<0.02 && (dark ? r>0.85 : r<0.15)) textPixels++;
            if (a>0.32 && a<0.5 && r-g>0.2 && (rest ? fabs(g-b)<0.1 : g-b>0.2)) energyPixels++;
        }
        check(textPixels>5,@"battery text contrasts in both native appearances");
        check(energyPixels>5,@"stronger orange or red energy is present");
        check(image.size.width+4<=115 && image.size.height==20,@"battery remains compact");
        __block NSColor *background;
        [appearance performAsCurrentDrawingAppearance:^{ background=[NSColor.windowBackgroundColor colorUsingColorSpace:NSColorSpace.sRGBColorSpace]; }];
        NSImage *preview=[NSImage imageWithSize:image.size flipped:NO drawingHandler:^BOOL(NSRect rect) {
            [background setFill]; NSRectFill(rect); [image drawInRect:rect]; return YES;
        }];
        NSBitmapImageRep *render=[NSBitmapImageRep imageRepWithData:preview.TIFFRepresentation];
        NSString *path=[NSString stringWithFormat:@"%@.%@-%@.png",output,theme[0],rest ? @"rest" : @"active"];
        [[render representationUsingType:NSBitmapImageFileTypePNG properties:@{}] writeToFile:path atomically:YES];
    }
}
static void checkReminderImage(NSView *view, BOOL night, NSString *output) {
    [view layoutSubtreeIfNeeded];
    NSBitmapImageRep *rep=[view bitmapImageRepForCachingDisplayInRect:view.bounds];
    [view cacheDisplayInRect:view.bounds toBitmapImageRep:rep];
    NSInteger width=rep.pixelsWide,height=rep.pixelsHigh;
    NSInteger left=width,right=0,top=height,bottom=0,ink=0,matching=0;
    CGFloat peak=0;
    CGFloat extent=MIN(width/1.5,height);
    NSInteger step=MAX(1,(NSInteger)(extent/300));
    for (NSInteger y=0;y<height;y+=step) for (NSInteger x=0;x<width;x+=step) {
        NSColor *pixel=[rep colorAtX:x y:y];
        CGFloat alpha=pixel.alphaComponent;
        peak=MAX(peak,alpha);
        if (alpha<=0.01) continue;
        left=MIN(left,x); right=MAX(right,x); top=MIN(top,y); bottom=MAX(bottom,y);
        if (alpha>0.2) {
            ink++;
            NSColor *c=[pixel colorUsingColorSpace:NSColorSpace.sRGBColorSpace];
            CGFloat r=c.redComponent,g=c.greenComponent,b=c.blueComponent;
            BOOL paleRed=r>0.8 && g>0.3 && g<0.75 && r-g>0.2 && fabs(g-b)<0.13;
            BOOL paleOrange=r>0.8 && g>0.48 && r-g>0.15 && g-b>0.15 && b>0.18;
            if (night ? paleRed : paleOrange) matching++;
        }
    }
    check(ink>100 && peak<0.95,@"large translucent text is visible");
    check(matching>ink*0.75,night ? @"night lettering is pale red" : @"daytime lettering is pale orange");
    check(left>0 && right<width-1 && top>0 && bottom<height-1,@"screen edges stay clear");
    check(right-left>extent*0.45 && bottom-top>extent*0.18,@"time reads at display scale in either orientation");
    check(fabs((left+right)*0.5-width*0.5)<width*0.08 && fabs((top+bottom)*0.5-height*0.5)<height*0.08,@"time is centered");
    NSData *png=[rep representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
    check([png writeToFile:[output stringByAppendingString:night ? @".night.png" : @".reminder.png"] atomically:YES],@"export reminder with alpha");
}
static void reminderTests(NSDictionary *prefs, NSCalendar *cal, NSString *output) {
    ATReminderController *reminder=[ATReminderController new];
    NSDate *now=[[NSISO8601DateFormatter new] dateFromString:@"2026-10-25T17:20:00+08:00"];
    ATDay *day=[ATDay at:now preferences:prefs calendar:cal];
    [reminder showDay:day reason:@"returned" eyeBreak:NO];
    NSView *view=reminder.firstVisibleView;
    check(reminder.visible && view.window.visible,@"return reminder appears");
    check([view.accessibilityLabel hasSuffix:@"，5.7 小时"],
          [NSString stringWithFormat:@"expected 5.7 小时, got %@",view.accessibilityLabel]);
    for (NSScreen *screen in NSScreen.screens) {
        NSInteger matches=0;
        for (NSWindow *window in NSApp.windows) {
            if (!window.visible || !NSEqualRects(window.frame,screen.frame)) continue;
            matches++;
            check(!window.opaque && !window.hasShadow && window.backgroundColor.alphaComponent==0,@"no backdrop or card shadow");
            check(window.ignoresMouseEvents && !window.canBecomeKeyWindow && !window.keyWindow,@"desktop keeps mouse and keyboard");
            check((window.collectionBehavior & NSWindowCollectionBehaviorFullScreenAuxiliary)!=0,@"can accompany full-screen apps");
        }
        check(matches==1,@"one edge-to-edge reminder on each display");
    }
    checkReminderImage(view,NO,output);
    ATDay *night=[ATDay at:[[NSISO8601DateFormatter new] dateFromString:@"2026-10-25T23:30:02+08:00"] preferences:prefs calendar:cal];
    [reminder showDay:night reason:@"afterBedtime" eyeBreak:NO];
    check([reminder.firstVisibleView.accessibilityLabel isEqual:@"当前时间，23:30:02"],@"night reminder announces local time");
    NSView *brief=reminder.firstVisibleView;
    [reminder updateForDay:[ATDay at:[night.now dateByAddingTimeInterval:1] preferences:prefs calendar:cal] suspended:NO];
    check(!reminder.persistent && reminder.firstVisibleView==brief && [brief.accessibilityLabel hasSuffix:@"23:30:03"],@"brief clock updates in place");
    NSTimeInterval t=100;
    void (^click)(NSEventType,NSTimeInterval)=^(NSEventType type,NSTimeInterval timestamp) {
        // mouseEventWithType: alone reports button zero even for synthetic right clicks.
        CGMouseButton button=type==NSEventTypeRightMouseDown ? kCGMouseButtonRight : kCGMouseButtonLeft;
        CGEventRef event=CGEventCreateMouseEvent(NULL,(CGEventType)type,CGPointZero,button);
        CGEventSetTimestamp(event,(CGEventTimestamp)(timestamp*NSEC_PER_SEC));
        [reminder handleMouseDown:[NSEvent eventWithCGEvent:event]];
        CFRelease(event);
    };
    NSTimeInterval step=NSEvent.doubleClickInterval/3;
    click(NSEventTypeLeftMouseDown,t);
    check(reminder.visible,@"one click keeps the prompt");
    click(NSEventTypeLeftMouseDown,t+step);
    check(reminder.visible,@"two clicks keep the prompt");
    t+=NSEvent.doubleClickInterval*2;
    click(NSEventTypeLeftMouseDown,t);
    check(reminder.visible,@"distant third click starts a new sequence");
    click(NSEventTypeRightMouseDown,t+step);
    click(NSEventTypeRightMouseDown,t+2*step);
    check(reminder.visible,@"different buttons do not combine");
    click(NSEventTypeRightMouseDown,t+3*step);
    check(!reminder.visible,@"three consecutive clicks dismiss the half-hour prompt");

    void (^key)(unsigned short,NSEventModifierFlags,BOOL,NSTimeInterval)=
    ^(unsigned short code,NSEventModifierFlags flags,BOOL repeat,NSTimeInterval timestamp) {
        [reminder handleKeyDown:[NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint
            modifierFlags:flags timestamp:timestamp windowNumber:0 context:nil characters:@""
            charactersIgnoringModifiers:@"" isARepeat:repeat keyCode:code]];
    };
    void (^space)(NSTimeInterval)=^(NSTimeInterval timestamp) { key(kVK_Space,0,NO,timestamp); };
    [reminder showDay:day reason:@"returned" eyeBreak:NO];
    space(t);
    check(reminder.visible,@"one space keeps the reminder");
    space(t+step);
    check(reminder.visible,@"two spaces keep the reminder");
    space(t+2*step);
    check(!reminder.visible && !reminder.diagnostics.count,@"three space presses dismiss every display");
    [reminder showDay:night reason:@"afterBedtime" eyeBreak:NO];
    space(t);
    key(kVK_Space,0,YES,t+step);
    key(kVK_Space,0,YES,t+2*step);
    check(reminder.visible,@"holding Space does not dismiss");
    for (NSInteger i=0;i<3;i++) key(kVK_Space,NSEventModifierFlagCommand,NO,t+i*step);
    check(reminder.visible,@"shortcuts do not count as space presses");
    space(t); space(t+step);
    key(kVK_ANSI_A,0,NO,t+2*step);
    space(t+3*step);
    check(reminder.visible,@"typing another key interrupts the sequence");
    space(t+4*step);
    t+=NSEvent.doubleClickInterval*3;
    space(t);
    check(reminder.visible,@"a late space starts over");
    space(t+step);
    click(NSEventTypeLeftMouseDown,t+2*step);
    space(t+3*step);
    check(reminder.visible,@"mouse and space presses cannot combine");
    space(t+4*step);
    [reminder showDay:day reason:@"eyeBreak" eyeBreak:YES];
    space(t+5*step);
    check(reminder.visible,@"a replacement reminder starts with a fresh count");
    space(t+6*step); space(t+7*step);
    check(!reminder.visible,@"three spaces dismiss an eye break");

    ATDay *(^atTime)(NSString *)=^ATDay *(NSString *time) {
        NSString *stamp=[NSString stringWithFormat:@"2026-10-26T%@+08:00",time];
        return [ATDay at:[[NSISO8601DateFormatter new] dateFromString:stamp] preferences:prefs calendar:cal];
    };
    [reminder updateForDay:atTime(@"00:00:00") suspended:NO];
    NSView *clock=reminder.firstVisibleView;
    check(reminder.persistent && [clock.accessibilityLabel isEqual:@"当前时间，00:00:00"],@"clock starts at one hour");
    check(![clock.layer animationForKey:@"reminderFade"] && !clock.window.canBecomeKeyWindow && clock.window.ignoresMouseEvents,@"persistent clock has no fade or input capture");
    for (NSInteger n=0;n<3;n++) click(NSEventTypeLeftMouseDown,t+n*step);
    for (NSInteger n=0;n<3;n++) space(t+n*step);
    check(reminder.firstVisibleView==clock && reminder.persistent,@"three spaces cannot dismiss the persistent clock");
    [reminder showDay:night reason:@"preview" eyeBreak:NO];
    check(reminder.firstVisibleView==clock && reminder.persistent,@"dismissal and previews cannot replace the clock");
    for (NSString *time in @[@"00:00:01",@"00:00:59",@"00:01:00",@"00:30:00",@"01:23:45",@"07:59:59"]) {
        [reminder updateForDay:atTime(time) suspended:NO];
        check(reminder.firstVisibleView==clock && [clock.accessibilityLabel hasSuffix:time],@"one live view across minute and hour boundaries");
        check([reminder diagnostics].count==NSScreen.screens.count,@"no stacked clocks");
        for (NSDictionary *window in [reminder diagnostics])
            check([window[@"clock"] isEqual:time] && [window[@"persistent"] boolValue],@"all displays show the same second");
    }
    checkReminderImage(clock,YES,output);
    [reminder updateForDay:atTime(@"07:59:59") suspended:YES];
    check(!reminder.visible && !reminder.persistent,@"suspension hides the live clock");
    [reminder updateForDay:atTime(@"07:59:59") suspended:NO];
    check(reminder.persistent && reminder.visible,@"resume restores the live clock");
    [reminder updateForDay:atTime(@"08:00:00") suspended:NO];
    check(!reminder.visible && !reminder.persistent,@"wake removes the clock");
    [reminder updateForDay:atTime(@"01:00:00") suspended:NO];
    NSMutableDictionary *later=[prefs mutableCopy]; later[@"sleep"]=@45;
    [reminder updateForDay:[ATDay at:atTime(@"01:00:00").now preferences:later calendar:cal] suspended:NO];
    check(!reminder.visible,@"moving bedtime later removes the persistent clock");
    [reminder showDay:atTime(@"22:30:00") reason:@"preparation" eyeBreak:NO];
    NSView *countdown=reminder.firstVisibleView;
    [reminder updateForDay:atTime(@"22:30:01") suspended:NO];
    check([countdown.accessibilityLabel isEqual:@"睡前准备，00:29:59"],
          [NSString stringWithFormat:@"expected 00:29:59, got %@",countdown.accessibilityLabel]);
    check(reminder.firstVisibleView==countdown,@"seconds update without replacing the panel");
    [reminder updateForDay:atTime(@"22:31:00") suspended:NO];
    check([countdown.accessibilityLabel hasSuffix:@"00:29:00"],@"countdown crosses minute boundaries");
    [reminder updateForDay:atTime(@"23:00:00") suspended:NO];
    check(!reminder.visible,@"countdown stops at bedtime without changing into a clock");
    [reminder showDay:atTime(@"22:00:00") reason:@"oneHour" eyeBreak:NO];
    NSView *hourView=reminder.firstVisibleView;
    [reminder updateForDay:atTime(@"22:00:01") suspended:NO];
    check(reminder.firstVisibleView==hourView && [hourView.accessibilityLabel hasSuffix:@"，59 分钟"],@"live prompt switches to minutes without a new window");
    checkReminderImage(hourView,NO,[output stringByAppendingString:@".minutes"]);
    [reminder showDay:atTime(@"22:15:00") reason:@"eyeBreak" eyeBreak:YES];
    check([reminder.firstVisibleView.accessibilityLabel hasSuffix:@"，45 分钟"],@"eye break uses minutes");
    check([ATStatusLabel(atTime(@"22:15:00")) hasPrefix:@"45 分钟"] && [ATStatusDescription(atTime(@"07:15:00")) containsString:@"45 分钟后起床"],@"status and rest tooltip show minutes");
    [reminder showDay:atTime(@"09:00:00") reason:@"eyeBreak" eyeBreak:YES];
    check([reminder.firstVisibleView.accessibilityLabel isEqual:@"让眼睛休息一下，今日剩余时间，14.0 小时"],@"eye break has a clear instruction and time");
    checkReminderImage(reminder.firstVisibleView,NO,[output stringByAppendingString:@".eyes"]);
    click(NSEventTypeLeftMouseDown,t);
    click(NSEventTypeLeftMouseDown,t+step);
    [reminder showDay:atTime(@"22:30:00") reason:@"preparation" eyeBreak:YES];
    click(NSEventTypeLeftMouseDown,t+2*step);
    [reminder updateForDay:atTime(@"22:30:02") suspended:NO];
    check([reminder.firstVisibleView.accessibilityLabel isEqual:@"让眼睛休息一下，睡前准备，00:29:58"],@"new prompt resets clicks and combined reminders keep live seconds");
    check(reminder.diagnostics.count==NSScreen.screens.count,@"one combined panel per screen");
    for (NSArray *sample in @[@[@"20:00",@"threeHours",@"3.0 小时"],@[@"22:00",@"oneHour",@"1.0 小时"],
                              @[@"22:30",@"preparation",@"00:30:00"],@[@"03:30",@"preview",@"03:30:00"],
                              @[@"00:00",@"preview",@"00:00:00"],@[@"01:30",@"preview",@"01:30:00"],
                              @[@"22:59",@"preview",@"00:01:00"],@[@"08:00",@"preview",@"15.0 小时"]]) {
        NSString *stamp=[NSString stringWithFormat:@"2026-10-25T%@:00+08:00",sample[0]];
        ATDay *item=[ATDay at:[[NSISO8601DateFormatter new] dateFromString:stamp] preferences:prefs calendar:cal];
        [reminder showDay:item reason:sample[1] eyeBreak:NO];
        check([reminder.firstVisibleView.accessibilityLabel hasSuffix:[@"，" stringByAppendingString:sample[2]]],@"reminder announces the correct time");
    }
    check(reminder.visible && [reminder diagnostics].count==NSScreen.screens.count,@"repeated requests replace the previous reminder");
    [reminder hide];
    check(!reminder.visible && !view.window.visible && !reminder.firstVisibleView,@"dismissal removes all reminder content");
}
int main(int argc, const char *argv[]) { @autoreleasepool {
    NSString *output=argc>1 ? @(argv[1]) : @".build/native/line-transition-samples.json";
    NSApplication *app=NSApplication.sharedApplication; [app setActivationPolicy:NSApplicationActivationPolicyAccessory];
    NSCalendar *cal=[[NSCalendar alloc] initWithCalendarIdentifier:NSCalendarIdentifierGregorian]; cal.timeZone=[NSTimeZone timeZoneWithName:@"Asia/Shanghai"];
    NSDictionary *prefs=ATDefaultPreferences(); ATLineController *line=[ATLineController new]; NSMutableArray *samples=[NSMutableArray new];
    statusImageTests(prefs,cal,output);
    NSArray *cases=@[@[@"15:30",@NO,@0.5],@[@"23:00",@YES,@1],@[@"03:30",@YES,@0.5],@[@"08:00",@NO,@0],
        @[@"21:29:59",@NO,@(1-5401.0/54000)],@[@"21:30",@NO,@0.9],@[@"21:30:01",@NO,@(1-5399.0/54000)],
        @[@"21:29:59",@NO,@(1-5401.0/54000)],@[@"21:30",@NO,@0.9],@[@"23:00",@YES,@1],@[@"15:30",@NO,@0.5]];
    NSMutableDictionary *normalByDisplay=[NSMutableDictionary new];
    ATDay *current=nil;
    for (NSArray *sample in cases) {
        NSString *clock=[sample[0] length]==5 ? [sample[0] stringByAppendingString:@":00"] : sample[0];
        NSDate *date=[[NSISO8601DateFormatter new] dateFromString:[NSString stringWithFormat:@"2026-10-25T%@+08:00",clock]];
        current=[ATDay at:date preferences:prefs calendar:cal]; [line update:current preferences:prefs suspended:NO]; [CATransaction flush];
        NSArray *states=[line diagnostics]; check(states.count>0,@"actual display available");
        for (NSDictionary *d in states) {
            BOOL rest=[sample[1] boolValue]; double fraction=[sample[2] doubleValue];
            NSRect frame=NSRectFromString(d[@"progressFrame"]), screen=NSRectFromString(d[@"frame"]);
            check([d[@"resting"] boolValue]==rest && [d[@"visible"] boolValue],@"mode switches on the same controller");
            check(fabs([d[@"progressFraction"] doubleValue]-fraction)<0.001,@"correct period fraction");
            check(rest ? fabs(NSMaxX(frame)-screen.size.width)<0.01 : frame.origin.x==0,@"correct growth or consumption anchor");
            check([d[@"red"] boolValue]==rest,@"solid red belongs to rest; waking time retains orange");
            check([d[@"spectrumVisible"] boolValue]==current.lowResource,@"crimson sweep appears only below the waking threshold");
            check([d[@"spectrumAnimations"] count]==((current.lowResource && [d[@"motionEnabled"] boolValue]) ? 1 : 0),@"shimmer starts and stops across threshold and period changes");
            check([d[@"linePulseDuration"] doubleValue]==0 && [d[@"lineModelOpacity"] doubleValue]==1,@"orange base stays bright without whole-line pulse in every mode");
            if (current.lowResource) {
                NSArray *base=d[@"lineColor"];
                check([base[0] doubleValue]>0.99 && [base[1] doubleValue]>0.55 && [base[2] doubleValue]<0.01,@"crimson sweep retains the orange base color");
                NSRect spectrum=NSRectFromString(d[@"spectrumFrame"]);
                check(spectrum.origin.x==0 && spectrum.size.width==frame.size.width && spectrum.size.height==frame.size.height,@"shimmer is clipped to the accurate progress area");
            }
            check([d[@"emphasized"] boolValue]==current.lowResource,@"only low waking resources enable stronger motion");
            if ([d[@"motionEnabled"] boolValue] && !rest) {
                NSDictionary *normal=normalByDisplay[d[@"display"]];
                if (!normal) { normal=d; normalByDisplay[d[@"display"]]=normal; }
                if (current.lowResource) {
                    check([d[@"flowDuration"] doubleValue]<[normal[@"flowDuration"] doubleValue]*0.75 && [d[@"waterDuration"] doubleValue]<[normal[@"waterDuration"] doubleValue]*0.75,@"crossing 10 percent accelerates running flow and water animations");
                    check([d[@"flowPeakOpacity"] doubleValue]>[normal[@"flowPeakOpacity"] doubleValue] && [d[@"ribbonPeakOpacity"] doubleValue]>[normal[@"ribbonPeakOpacity"] doubleValue] && [d[@"ribbonWidth"] doubleValue]>[normal[@"ribbonWidth"] doubleValue],@"low-resource flow and ripples become more visible");
                } else {
                    check([d[@"flowDuration"] isEqual:normal[@"flowDuration"]] && [d[@"waterDuration"] isEqual:normal[@"waterDuration"]] && [d[@"flowPeakOpacity"] isEqual:normal[@"flowPeakOpacity"]],@"normal motion returns after clock or period changes");
                }
                check(NSRectFromString(d[@"flowBandFrame"]).size.width<=56,@"stronger motion stays local to the endpoint");
            }
            if (rest) {
                check([d[@"waterAnimations"] count]==0 && empty(d[@"flowAnimations"]) && empty(d[@"ribbonAnimations"]),@"water stops in rest mode");
                if (![d[@"reduceMotion"] boolValue]) check(!empty(d[@"sparkAnimations"]),@"rest starts sparks");
            } else {
                check(empty(d[@"sparkAnimations"]),@"sparks stop in waking mode");
                if (fraction>0 && ![d[@"reduceMotion"] boolValue]) check([d[@"waterAnimations"] count]>0,@"waking mode restores water");
            }
        }
        [line update:current preferences:prefs suspended:NO];
        NSArray *repeated=[line diagnostics];
        for (NSUInteger i=0;i<states.count;i++) {
            check([states[i][@"waterAnimationStart"] isEqual:repeated[i][@"waterAnimationStart"]],@"ordinary refresh does not restart the motion loop");
            check([states[i][@"spectrumAnimationStart"] isEqual:repeated[i][@"spectrumAnimationStart"]],@"ordinary refresh preserves shimmer phase");
        }
        [samples addObject:@{@"clock":sample[0],@"lines":states}];
    }
    current=[ATDay at:[[NSISO8601DateFormatter new] dateFromString:@"2026-10-25T21:30:00+08:00"] preferences:prefs calendar:cal];
    [line update:current preferences:prefs suspended:NO];
    [line update:current preferences:prefs suspended:YES];
    [[NSJSONSerialization dataWithJSONObject:[line diagnostics] options:NSJSONWritingPrettyPrinted error:nil] writeToFile:[output stringByAppendingString:@".hidden.json"] atomically:YES];
    for (NSDictionary *d in [line diagnostics]) check(![d[@"visible"] boolValue] && empty(d[@"sparkAnimations"]) && empty(d[@"flowAnimations"]) && [d[@"waterAnimations"] count]==0 && [d[@"spectrumAnimations"] count]==0 && [d[@"linePulseDuration"] doubleValue]==0 && [d[@"lineModelOpacity"] doubleValue]==1,@"suspension clears all effects and restores full static opacity");
    [line update:current preferences:prefs suspended:NO];
    for (NSDictionary *d in [line diagnostics]) {
        check([d[@"visible"] boolValue] && [d[@"emphasized"] boolValue],@"resume restores low-resource line");
        if (![d[@"reduceMotion"] boolValue]) check([d[@"waterDuration"] doubleValue]>0 && [d[@"waterDuration"] doubleValue]<[normalByDisplay[d[@"display"]][@"waterDuration"] doubleValue] && [d[@"spectrumAnimations"] count]==1 && [d[@"linePulseDuration"] doubleValue]==0 && [d[@"lineModelOpacity"] doubleValue]==1,@"resume restores crimson motion while the whole line stays bright");
    }
    [line hide];
    reminderTests(prefs,cal,output);
    [[NSJSONSerialization dataWithJSONObject:samples options:NSJSONWritingPrettyPrinted error:nil] writeToFile:output atomically:YES];
    printf("PASS: %ld native battery, line and reminder checks\n",(long)checks);
} return 0; }
