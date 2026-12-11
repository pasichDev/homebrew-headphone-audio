#import "ResonoLiberty5Request.h"

NS_ASSUME_NONNULL_BEGIN
@interface ResonoBatteryMonitor : NSObject
@property (nonatomic, copy, nullable) void (^didChange)(void);
- (nullable ResonoBatterySnapshot *)readingForDevice:(nullable IOBluetoothDevice *)device;
- (void)reset;
@end
NS_ASSUME_NONNULL_END
