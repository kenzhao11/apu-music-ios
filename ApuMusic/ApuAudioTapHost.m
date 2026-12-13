#import <Foundation/Foundation.h>
#import "ApuAudioTap.h"

// Presence of an Objective-C source enables the ObjC runtime/module support
// the bridging header needs (AVFoundation is an ObjC framework). The tap
// itself is pure C in ApuAudioTap.c; this class is never instantiated.
@interface ApuAudioTapHost : NSObject
@end

@implementation ApuAudioTapHost
@end
