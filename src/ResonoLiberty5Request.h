#import <IOBluetooth/IOBluetooth.h>

BOOL Liberty5HasControlService(IOBluetoothDevice *device);

@interface ResonoLiberty5Request : NSObject <IOBluetoothRFCOMMChannelDelegate>
- (instancetype)initWithDevice:(IOBluetoothDevice *)device;
- (void)enableLDAC:(void (^)(NSString *error))completion;
// 0 = noise cancellation, 1 = transparency, 2 = normal.
- (void)setAmbientMode:(NSInteger)mode completion:(void (^)(NSString *error))completion;
@end
