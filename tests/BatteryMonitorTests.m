#import "ResonoBatteryMonitor.h"
#import "HandsfreeGateway.h"
#include <assert.h>
#include <sys/socket.h>
#include <unistd.h>

@interface TestHeadphones : NSObject
@property (nonatomic, copy) NSString *addressString;
@property (nonatomic) BOOL isConnected;
@end
@implementation TestHeadphones
@end

@interface TestBatteryRequest : ResonoLiberty5Request
@property (nonatomic, copy) void (^reply)(ResonoBatterySnapshot *, NSString *);
@property (nonatomic) NSUInteger cancellations;
@end
@implementation TestBatteryRequest
- (void)readBattery:(void (^)(ResonoBatterySnapshot *, NSString *))completion {
    assert(!self.reply);
    self.reply = completion;
}
- (void)cancel {
    self.cancellations++;
    self.reply(nil, @"Cancelled");
}
@end

@interface TestBatteryMonitor : ResonoBatteryMonitor
@property (nonatomic) NSTimeInterval now;
@property (nonatomic) NSUInteger requests;
@property (nonatomic) BOOL unsupported;
@property (nonatomic, strong) TestBatteryRequest *latest;
@end
@implementation TestBatteryMonitor
- (NSTimeInterval)currentUptime { return self.now; }
- (ResonoLiberty5Request *)requestForDevice:(IOBluetoothDevice *)device {
    assert(device.isConnected);
    self.requests++;
    self.latest = self.unsupported ? nil : [[TestBatteryRequest alloc] initWithDevice:nil];
    return self.latest;
}
@end

static IOBluetoothDevice *Headphones(NSString *address) {
    TestHeadphones *headphones = [TestHeadphones new];
    headphones.addressString = address;
    headphones.isConnected = YES;
    return (IOBluetoothDevice *)headphones;
}

static void CheckCacheAndFailure(void) {
    TestBatteryMonitor *monitor = [TestBatteryMonitor new];
    monitor.now = 100;
    __block NSUInteger changes = 0;
    monitor.didChange = ^{ changes++; };
    IOBluetoothDevice *device = Headphones(@"A");
    // macOS can return different device objects for the same address.
    IOBluetoothDevice *sameDevice = Headphones(@"A");
    assert(![monitor readingForDevice:device] && ![monitor readingForDevice:sameDevice]);
    assert(monitor.requests == 1);
    ResonoBatterySnapshot *initial = [ResonoBatterySnapshot new];
    monitor.latest.reply(initial, nil);
    monitor.now = 129.9;
    assert([monitor readingForDevice:sameDevice] == initial && monitor.requests == 1 && changes == 1);
    monitor.now = 130;
    assert([monitor readingForDevice:device] == initial && monitor.requests == 2);
    assert([monitor readingForDevice:device] == initial && monitor.requests == 2);
    monitor.latest.reply(nil, @"No reading");
    assert(![monitor readingForDevice:device] && monitor.requests == 2 && changes == 2);
    monitor.now = 160;
    assert(![monitor readingForDevice:device] && monitor.requests == 3);
    ResonoBatterySnapshot *updated = [ResonoBatterySnapshot new];
    monitor.latest.reply(updated, nil);
    assert([monitor readingForDevice:device] == updated && changes == 3);
}

static void CheckSwitchAndReset(void) {
    TestBatteryMonitor *monitor = [TestBatteryMonitor new];
    __block NSUInteger changes = 0;
    monitor.didChange = ^{ changes++; };
    IOBluetoothDevice *a = Headphones(@"A"), *b = Headphones(@"B");
    assert(![monitor readingForDevice:a]);
    TestBatteryRequest *first = monitor.latest;
    assert(![monitor readingForDevice:b] && monitor.requests == 2 && first.cancellations == 1);
    first.reply([ResonoBatterySnapshot new], nil);
    assert(![monitor readingForDevice:b] && !changes && monitor.requests == 2);
    ResonoBatterySnapshot *second = [ResonoBatterySnapshot new];
    monitor.latest.reply(second, nil);
    assert([monitor readingForDevice:b] == second && changes == 1);
    assert(![monitor readingForDevice:a] && monitor.requests == 3);
    TestBatteryRequest *pending = monitor.latest;
    [monitor reset];
    assert(pending.cancellations == 1);
    pending.reply(second, nil);
    assert(![monitor readingForDevice:a] && monitor.requests == 4 && changes == 1);
    TestBatteryRequest *beforeDisconnect = monitor.latest;
    ((TestHeadphones *)a).isConnected = NO;
    assert(![monitor readingForDevice:a] && beforeDisconnect.cancellations == 1);
    beforeDisconnect.reply(second, nil);
    assert(![monitor readingForDevice:nil] && monitor.requests == 4 && changes == 1);
}

static void CheckUnsupported(void) {
    TestBatteryMonitor *monitor = [TestBatteryMonitor new];
    monitor.unsupported = YES;
    IOBluetoothDevice *device = Headphones(@"A");
    assert(![monitor readingForDevice:nil] && !monitor.requests);
    assert(![monitor readingForDevice:device] && monitor.requests == 1);
    assert(![monitor readingForDevice:device] && monitor.requests == 1);
    monitor.now = 31;
    assert(![monitor readingForDevice:device] && monitor.requests == 2);
}

static void CheckGenericBattery(void) {
    int pair[2];
    assert(socketpair(AF_UNIX, SOCK_STREAM, 0, pair) == 0);
    L2CAPSocket *socket = [[L2CAPSocket alloc] initWithFD:pair[0] outMTU:128];
    HandsfreeGateway *gateway = [[HandsfreeGateway alloc] initWithSocket:socket];
    __block NSUInteger changes = 0;
    gateway.batteryHandler = ^(int percent) { changes++; };
    void (^report)(NSString *) = ^(NSString *line) {
        socket.packetHandler([[line stringByAppendingString:@"\r"] dataUsingEncoding:NSASCIIStringEncoding]);
    };
    report(@"AT+BIEV=2,255");
    assert(gateway.batteryPercent == -1 && !changes);
    report(@"AT+BIEV=2, 48");
    assert(gateway.batteryPercent == 48 && changes == 1);
    for (NSString *invalid in @[@"AT+BIEV=2,255", @"AT+BIEV=2,no", @"AT+BIEV=2,",
                                @"AT+BIEV=2x,1", @"AT+BIEV=2,9x", @"AT+BIEV=2,-1", @"AT+BIEV=2,50,",
                                @"AT+IPHONEACCEV=1,1,no", @"AT+IPHONEACCEV=2,1,4", @"AT+IPHONEACCEV=0,1,4",
                                @"AT+IPHONEACCEV=1,1,10", @"AT+IPHONEACCEV=1,a,0", @"AT+IPHONEACCEV=2,1,9,2,x",
                                @"AT+IPHONEACCEV=1,1,99999999999999", @"AT+IPHONEACCEV=1,2,1"]) {
        report(invalid);
        assert(gateway.batteryPercent == 48 && changes == 1);
    }
    report(@"AT+BIEV=2,0");
    assert(gateway.batteryPercent == 0 && changes == 2);
    report(@"AT+IPHONEACCEV=2,2,1,1,0");
    assert(gateway.batteryPercent == 10 && changes == 3);
    report(@"AT+IPHONEACCEV=1,1,9");
    assert(gateway.batteryPercent == 100 && changes == 4);
    report(@"AT+BIEV=2,100");
    assert(gateway.batteryPercent == 100 && changes == 4);
    [gateway close];
    close(pair[1]);
}

int main(void) {
    @autoreleasepool {
        CheckCacheAndFailure();
        CheckSwitchAndReset();
        CheckUnsupported();
        CheckGenericBattery();
    }
}
