#import <Cocoa/Cocoa.h>
#import "TimeCore.h"

NSColor *ATAccent(void);
NSString *ATStatusLabel(ATDay *day);
NSString *ATStatusDescription(ATDay *day);
NSImage *ATStatusImage(ATDay *day, NSAppearance *appearance);

@interface ATGridView : NSView
@property ATDay *day;
@end

@interface ATCanvas : NSView
@end

@interface ATPanel : NSPanel
@property BOOL acceptsKeyboard;
@end

@interface ATReminderController : NSObject
@property(readonly) BOOL visible;
@property(readonly) BOOL persistent;
- (void)updateForDay:(ATDay *)day suspended:(BOOL)suspended;
- (void)handleMouseDown:(NSEvent *)event;
- (void)handleKeyDown:(NSEvent *)event;
- (void)showDay:(ATDay *)day reason:(NSString *)reason eyeBreak:(BOOL)eyeBreak;
- (void)hide;
- (NSArray<NSDictionary *> *)diagnostics;
- (NSView *)firstVisibleView;
@end

@interface ATLineController : NSObject
- (void)update:(ATDay *)day preferences:(NSDictionary *)preferences suspended:(BOOL)suspended;
- (void)hide;
- (NSArray<NSDictionary *> *)diagnostics;
@end

NSTextField *ATLabel(NSView *parent, NSString *text, NSRect frame, CGFloat size, NSColor *color, NSFontWeight weight);
NSButton *ATButton(NSView *parent, NSString *title, NSRect frame, id target, SEL action);
NSVisualEffectView *ATMaterial(NSSize size);
void ATMakeIcon(NSString *destination);
