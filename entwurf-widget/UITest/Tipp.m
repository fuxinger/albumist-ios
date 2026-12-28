// Only for measuring in the throwaway trial: the event goes to the simulator the way XCTest itself sends it. Built without ARC.
#import "Tipp.h"
#import <objc/message.h>

double tippe(double x, double y, double lang) {
    Class Weg = NSClassFromString(@"XCPointerEventPath"), Ereignis = NSClassFromString(@"XCSynthesizedEventRecord"), Geraet = NSClassFromString(@"XCUIDevice");
    SEL anfang = NSSelectorFromString(@"initForTouchAtPoint:offset:"), hoch = NSSelectorFromString(@"liftUpAtOffset:");
    SEL neu = NSSelectorFromString(@"initWithName:interfaceOrientation:"), dazu = NSSelectorFromString(@"addPointerEventPath:");
    if (!Weg || !Ereignis || ![Weg instancesRespondToSelector:anfang] || ![Weg instancesRespondToSelector:hoch] || ![Ereignis instancesRespondToSelector:neu]
        || ![Ereignis instancesRespondToSelector:dazu]) {
        NSLog(@"PROBE kein schneller Tipp: %@ %@", Weg, Ereignis);
        return 0;
    }
    id weg = ((id (*)(id, SEL, CGPoint, double))objc_msgSend)([Weg alloc], anfang, CGPointMake(x, y), 0.0);
    ((void (*)(id, SEL, double))objc_msgSend)(weg, hoch, lang);
    id ereignis = ((id (*)(id, SEL, NSString *, NSInteger))objc_msgSend)([Ereignis alloc], neu, @"Tipp", 1);
    ((void (*)(id, SEL, id))objc_msgSend)(ereignis, dazu, weg);
    SEL geber = NSSelectorFromString(@"eventSynthesizer"), gib = NSSelectorFromString(@"synthesizeEvent:completion:"), los = NSSelectorFromString(@"synthesizeWithError:");
    id geraet = ((id (*)(id, SEL))objc_msgSend)(Geraet, NSSelectorFromString(@"sharedDevice"));
    id sender = [geraet respondsToSelector:geber] ? ((id (*)(id, SEL))objc_msgSend)(geraet, geber) : nil;
    __block BOOL gut = NO;
    double jetzt = [NSDate date].timeIntervalSince1970;
    if (sender && [sender respondsToSelector:gib]) {
        dispatch_semaphore_t fertig = dispatch_semaphore_create(0);
        ((void (*)(id, SEL, id, void (^)(BOOL, NSError *)))objc_msgSend)(sender, gib, ereignis, ^(BOOL ok, NSError *fehler) {
            gut = ok;
            if (fehler) NSLog(@"PROBE Tipp: %@", fehler);
            dispatch_semaphore_signal(fertig);
        });
        for (int i = 0; i < 300 && dispatch_semaphore_wait(fertig, DISPATCH_TIME_NOW) != 0; i++) [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
    } else if ([ereignis respondsToSelector:los]) {
        NSError *fehler = nil;
        gut = ((BOOL (*)(id, SEL, NSError **))objc_msgSend)(ereignis, los, &fehler);
        if (fehler) NSLog(@"PROBE Tipp: %@", fehler);
    }
    return gut ? jetzt : 0;
}
