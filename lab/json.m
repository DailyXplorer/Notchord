#import <Foundation/Foundation.h>
int main(void) { @autoreleasepool {
  unichar c[] = {0x41, 0xD83D};
  NSString *s = [NSString stringWithCharacters:c length:2];
  @try {
    NSError *e = nil;
    NSData *d = [NSJSONSerialization dataWithJSONObject:@{@"t": s} options:0 error:&e];
    NSLog(@"lone surrogate -> %@ error %@", d, e);
  } @catch (NSException *x) { NSLog(@"lone surrogate -> exception %@", x); }
} }
