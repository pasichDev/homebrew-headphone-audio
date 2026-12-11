#import "Liberty5.h"
#include <assert.h>

@interface Probe : Liberty5Request
@property NSUInteger writes;
@end
@implementation Probe
- (void)writeCommand:(uint8_t)command value:(BOOL)includeValue {
    assert(command == 0xff && includeValue);
    self.writes++;
}
@end

static void CheckState(const char *model, uint8_t flag, NSUInteger size, NSUInteger writes, BOOL expectError) {
    uint8_t frame[164] = {9, 255, 0, 0, 1, 1, 1};
    frame[7] = (uint8_t)size;
    memcpy(frame+9+16, model, 4);
    frame[9+129] = flag;
    for (NSUInteger i = 0; i < size-1; i++) frame[size-1] += frame[i];
    Probe *request = [[Probe alloc] initWithDevice:nil];
    __block BOOL errored = NO;
    void (^completion)(NSString *) = ^(NSString *error) { errored = error != nil; };
    [request setValue:[completion copy] forKey:@"completion"];
    [request rfcommChannelData:nil data:frame length:7];
    [request rfcommChannelData:nil data:frame+7 length:size-7];
    assert(request.writes == writes && errored == expectError);
}
int main(void) {
    @autoreleasepool {
        CheckState("3957", 0, 164, 1, NO);
        CheckState("3957", 1, 164, 0, NO);
        CheckState("3957", 2, 164, 0, YES);
        CheckState("3957", 0, 120, 0, YES);
        CheckState("3947", 0, 164, 0, YES);
    }
}
