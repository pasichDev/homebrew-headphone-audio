#import <IOBluetooth/IOBluetooth.h>

NS_ASSUME_NONNULL_BEGIN

BOOL Liberty5HasControlService(IOBluetoothDevice * _Nullable device);

@interface ResonoBatterySnapshot : NSObject
@property (nonatomic, readonly, nullable) NSNumber *leftPercent;
@property (nonatomic, readonly, nullable) NSNumber *rightPercent;
@property (nonatomic, readonly, nullable) NSNumber *casePercent;
@property (nonatomic, readonly) BOOL leftCharging, rightCharging;
@end

@interface ResonoLiberty5Request : NSObject <IOBluetoothRFCOMMChannelDelegate>
- (instancetype)initWithDevice:(nullable IOBluetoothDevice *)device;
- (void)readBattery:(void (^)(ResonoBatterySnapshot * _Nullable snapshot, NSString * _Nullable error))completion;
- (void)cancel;
- (void)enableLDAC:(void (^)(NSString * _Nullable error))completion;
// 0 = noise cancellation, 1 = transparency, 2 = normal.
- (void)setAmbientMode:(NSInteger)mode completion:(void (^)(NSString * _Nullable error))completion;
@end

NS_ASSUME_NONNULL_END
