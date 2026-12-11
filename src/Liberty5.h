#import <IOBluetooth/IOBluetooth.h>

BOOL Liberty5HasControlService(IOBluetoothDevice *device);

@interface Liberty5Request : NSObject <IOBluetoothRFCOMMChannelDelegate>
- (instancetype)initWithDevice:(IOBluetoothDevice *)device;
- (void)enableLDAC:(void (^)(NSString *error))completion;
@end
