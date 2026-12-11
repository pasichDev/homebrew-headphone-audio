#import "ResonoBatteryMonitor.h"

@implementation ResonoBatteryMonitor {
    NSString *_address;
    NSTimeInterval _nextRead;
    ResonoBatterySnapshot *_reading;
    ResonoLiberty5Request *_request;
}

- (void)reset {
    ResonoLiberty5Request *pending = _request;
    _request = nil;
    _address = nil;
    _nextRead = 0;
    _reading = nil;
    [pending cancel];
}

- (ResonoLiberty5Request *)requestForDevice:(IOBluetoothDevice *)device {
    return Liberty5HasControlService(device) ? [[ResonoLiberty5Request alloc] initWithDevice:device] : nil;
}

- (NSTimeInterval)currentUptime { return NSProcessInfo.processInfo.systemUptime; }

- (ResonoBatterySnapshot *)readingForDevice:(IOBluetoothDevice *)device {
    NSString *address = device.isConnected ? device.addressString : nil;
    if (![_address isEqual:address]) {
        [self reset];
        _address = [address copy];
    }
    NSTimeInterval now = [self currentUptime];
    if (!_address.length || _request || now < _nextRead) return _reading;
    // The panel refreshes more frequently than the ten-step battery gauges.
    _nextRead = now + 30;
    _request = [self requestForDevice:device];
    if (!_request) { _reading = nil; return nil; }
    __weak ResonoBatteryMonitor *weakSelf = self;
    __weak ResonoLiberty5Request *expected = _request;
    [_request readBattery:^(ResonoBatterySnapshot *snapshot, NSString *error) {
        ResonoBatteryMonitor *monitor = weakSelf;
        if (!monitor || !monitor->_request || monitor->_request != expected) return;
        monitor->_request = nil;
        monitor->_reading = snapshot;
        if (monitor.didChange) monitor.didChange();
    }];
    return _reading;
}
@end
