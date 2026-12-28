#import <CoreGraphics/CoreGraphics.h>
#import <Foundation/Foundation.h>

/// Touches the screen at once, without XCTest's waiting before a tap. Returns the time of the touch (seconds since 1970), or 0 if this Xcode has no such way.
double tippe(double x, double y, double lang);
