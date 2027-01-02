//
// --------------------------------------------------------------------------
// RazerBLEBindingConfigurator.m
// Created for Mac Mouse Fix (https://github.com/noah-nuebling/mac-mouse-fix)
// Licensed under the MMF License (https://github.com/noah-nuebling/mac-mouse-fix/blob/master/License)
// --------------------------------------------------------------------------
//

#import "RazerBLEBindingConfigurator.h"
#import "Logging.h"

@import CoreBluetooth;

static NSString *const kRazerVendorServiceUUIDString = @"52401523-F97C-7F90-0E7F-6C6F4E36DB1C";
static NSString *const kRazerVendorWriteUUIDString = @"52401524-F97C-7F90-0E7F-6C6F4E36DB1C";
static NSString *const kRazerVendorNotifyUUIDString = @"52401525-F97C-7F90-0E7F-6C6F4E36DB1C";
static const NSTimeInterval kRazerBLEConfigurationTimeout = 12.0;

@implementation RazerBLEBindingConfigurator {
    dispatch_queue_t _queue;
    CBCentralManager *_central;
    CBPeripheral *_peripheral;
    CBCharacteristic *_writeCharacteristic;
    CBCharacteristic *_notifyCharacteristic;
    CBUUID *_serviceUUID;
    CBUUID *_writeUUID;
    CBUUID *_notifyUUID;

    BOOL _running;
    BOOL _awaitingAck;
    NSUInteger _generation;
    uint8_t _nextRequestID;
    uint8_t _currentRequestID;
    NSUInteger _commandIndex;
    NSUInteger _frameIndex;
    NSArray<NSDictionary *> *_commands;
    void (^_completion)(BOOL, NSString *);
}

+ (instancetype)shared {
    static RazerBLEBindingConfigurator *shared = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        shared = [[self alloc] init];
    });
    return shared;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _queue = dispatch_queue_create("com.nuebling.mac-mouse-fix.razer-ble", DISPATCH_QUEUE_SERIAL);
        _serviceUUID = [CBUUID UUIDWithString:kRazerVendorServiceUUIDString];
        _writeUUID = [CBUUID UUIDWithString:kRazerVendorWriteUUIDString];
        _notifyUUID = [CBUUID UUIDWithString:kRazerVendorNotifyUUIDString];
    }
    return self;
}

- (void)configureV3XSideButtonsWithCompletion:(void (^ _Nullable)(BOOL, NSString *))completion {
    dispatch_async(_queue, ^{
        if (self->_running) {
            self->_completion = nil;
            dispatch_async(dispatch_get_main_queue(), ^{
                if (completion) completion(NO, @"A Razer side-button configuration is already in progress.");
            });
            return;
        }

        self->_running = YES;
        self->_awaitingAck = NO;
        self->_completion = [completion copy];
        self->_peripheral = nil;
        self->_writeCharacteristic = nil;
        self->_notifyCharacteristic = nil;
        self->_commandIndex = 0;
        self->_frameIndex = 0;
        self->_nextRequestID = 0x40;
        self->_commands = [self canonicalCommands];

        NSUInteger generation = ++self->_generation;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kRazerBLEConfigurationTimeout * NSEC_PER_SEC)), self->_queue, ^{
            if (self->_running && self->_generation == generation) {
                [self finishWithSuccess:NO message:@"Timed out while configuring the Razer mouse over Bluetooth."];
            }
        });

        if (!self->_central) {
            self->_central = [[CBCentralManager alloc] initWithDelegate:self queue:self->_queue options:nil];
        } else {
            [self handleCentralState:self->_central.state];
        }
    });
}

- (NSArray<NSDictionary *> *)canonicalCommands {
    /// The Razer button-bind payload is `[profile=1][slot][layer=0][action][params...]`.
    /// Mouse button actions use action 0x01 with the HID button ID in byte 5.
    /// Keyboard actions use action 0x02 with `[modifier][HID key]`; F13 is HID usage 0x68.
    uint8_t back[10]    = {0x01, 0x04, 0x00, 0x01, 0x01, 0x04, 0x00, 0x00, 0x00, 0x00};
    uint8_t forward[10] = {0x01, 0x05, 0x00, 0x01, 0x01, 0x05, 0x00, 0x00, 0x00, 0x00};
    uint8_t f13[10]     = {0x01, 0x39, 0x00, 0x02, 0x02, 0x00, 0x68, 0x00, 0x00, 0x00};
    return @[
        @{ @"name": @"front side button -> Back",    @"slot": @0x04, @"payload": [NSData dataWithBytes:back length:sizeof(back)] },
        @{ @"name": @"back side button -> Forward",  @"slot": @0x05, @"payload": [NSData dataWithBytes:forward length:sizeof(forward)] },
        @{ @"name": @"Hypershift/Sniper -> F13",     @"slot": @0x39, @"payload": [NSData dataWithBytes:f13 length:sizeof(f13)] },
    ];
}

#pragma mark - Central / Peripheral

- (void)handleCentralState:(CBManagerState)state {
    if (!_running) return;
    switch (state) {
        case CBManagerStatePoweredOn:
            [self findPeripheral];
            break;
        case CBManagerStateUnauthorized:
            [self finishWithSuccess:NO message:@"Bluetooth permission is not granted. Allow Mac Mouse Fix Helper in System Settings → Privacy & Security → Bluetooth, then try again."];
            break;
        case CBManagerStatePoweredOff:
            [self finishWithSuccess:NO message:@"Bluetooth is turned off."];
            break;
        case CBManagerStateUnsupported:
            [self finishWithSuccess:NO message:@"Bluetooth Low Energy is not supported on this Mac."];
            break;
        default:
            break;
    }
}

- (nullable CBPeripheral *)matchingPeripheralIn:(NSArray<CBPeripheral *> *)peripherals {
    for (CBPeripheral *peripheral in peripherals) {
        NSString *name = peripheral.name ?: @"";
        if ([name localizedCaseInsensitiveContainsString:@"bsk v3 x"] ||
            [name localizedCaseInsensitiveContainsString:@"basilisk v3 x"]) {
            return peripheral;
        }
    }
    return nil;
}

- (void)findPeripheral {
    NSArray<CBPeripheral *> *connected = [_central retrieveConnectedPeripheralsWithServices:@[_serviceUUID]];
    CBPeripheral *peripheral = [self matchingPeripheralIn:connected];
    if (peripheral) {
        [self connectPeripheral:peripheral];
        return;
    }
    DDLogInfo("Razer BLE: scanning for a connected Basilisk V3 X HyperSpeed");
    [_central scanForPeripheralsWithServices:@[_serviceUUID] options:nil];
}

- (void)connectPeripheral:(CBPeripheral *)peripheral {
    DDLogInfo("Razer BLE: connecting to %@", peripheral.name ?: @"<unknown>");
    _peripheral = peripheral;
    peripheral.delegate = self;
    [_central connectPeripheral:peripheral options:nil];
}

- (void)centralManagerDidUpdateState:(CBCentralManager *)central {
    [self handleCentralState:central.state];
}

- (void)centralManager:(CBCentralManager *)central didDiscoverPeripheral:(CBPeripheral *)peripheral advertisementData:(NSDictionary<NSString *, id> *)advertisementData RSSI:(NSNumber *)RSSI {
    if (!_running) return;
    if (![self matchingPeripheralIn:@[peripheral]]) return;
    [central stopScan];
    [self connectPeripheral:peripheral];
}

- (void)centralManager:(CBCentralManager *)central didConnectPeripheral:(CBPeripheral *)peripheral {
    if (!_running || peripheral != _peripheral) return;
    DDLogInfo("Razer BLE: connected; discovering vendor service");
    [peripheral discoverServices:@[_serviceUUID]];
}

- (void)centralManager:(CBCentralManager *)central didFailToConnectPeripheral:(CBPeripheral *)peripheral error:(nullable NSError *)error {
    if (!_running || peripheral != _peripheral) return;
    [self finishWithSuccess:NO message:[NSString stringWithFormat:@"Failed to connect to the Razer mouse: %@", error.localizedDescription ?: @"unknown error"]];
}

- (void)centralManager:(CBCentralManager *)central didDisconnectPeripheral:(CBPeripheral *)peripheral error:(nullable NSError *)error {
    if (!_running || peripheral != _peripheral) return;
    [self finishWithSuccess:NO message:[NSString stringWithFormat:@"The Razer mouse disconnected during configuration: %@", error.localizedDescription ?: @"unknown error"]];
}

- (void)peripheral:(CBPeripheral *)peripheral didDiscoverServices:(nullable NSError *)error {
    if (!_running || peripheral != _peripheral) return;
    if (error) {
        [self finishWithSuccess:NO message:[NSString stringWithFormat:@"Vendor service discovery failed: %@", error.localizedDescription]];
        return;
    }
    CBService *service = nil;
    for (CBService *candidate in peripheral.services ?: @[]) {
        if ([candidate.UUID isEqual:_serviceUUID]) { service = candidate; break; }
    }
    if (!service) {
        [self finishWithSuccess:NO message:@"The Razer vendor service was not exposed by this mouse."];
        return;
    }
    [peripheral discoverCharacteristics:@[_writeUUID, _notifyUUID] forService:service];
}

- (void)peripheral:(CBPeripheral *)peripheral didDiscoverCharacteristicsForService:(CBService *)service error:(nullable NSError *)error {
    if (!_running || peripheral != _peripheral) return;
    if (error) {
        [self finishWithSuccess:NO message:[NSString stringWithFormat:@"Vendor characteristic discovery failed: %@", error.localizedDescription]];
        return;
    }
    for (CBCharacteristic *characteristic in service.characteristics ?: @[]) {
        if ([characteristic.UUID isEqual:_writeUUID]) _writeCharacteristic = characteristic;
        if ([characteristic.UUID isEqual:_notifyUUID]) _notifyCharacteristic = characteristic;
    }
    if (!_writeCharacteristic || !_notifyCharacteristic) {
        [self finishWithSuccess:NO message:@"The Razer vendor characteristics were not exposed by this mouse."];
        return;
    }
    [peripheral setNotifyValue:YES forCharacteristic:_notifyCharacteristic];
}

- (void)peripheral:(CBPeripheral *)peripheral didUpdateNotificationStateForCharacteristic:(CBCharacteristic *)characteristic error:(nullable NSError *)error {
    if (!_running || peripheral != _peripheral || characteristic != _notifyCharacteristic) return;
    if (error) {
        [self finishWithSuccess:NO message:[NSString stringWithFormat:@"Enabling Razer notifications failed: %@", error.localizedDescription]];
        return;
    }
    if (characteristic.isNotifying) {
        DDLogInfo("Razer BLE: notifications enabled; writing canonical side-button bindings");
        [self sendCurrentFrame];
    }
}

#pragma mark - Vendor writes

- (void)sendCurrentFrame {
    if (!_running) return;
    if (_commandIndex >= _commands.count) {
        [self finishWithSuccess:YES message:@"Basilisk V3 X HyperSpeed side buttons are now configured. Front side button = Back (Button 4), back side button = Forward (Button 5), Hypershift/Sniper = F13 (Button 6)."];
        return;
    }

    NSDictionary *command = _commands[_commandIndex];
    if (_frameIndex == 0) {
        _currentRequestID = _nextRequestID++;
        uint8_t header[8] = {_currentRequestID, 0x0A, 0x00, 0x00, 0x08, 0x04, 0x01, (uint8_t)[command[@"slot"] unsignedCharValue]};
        NSData *headerData = [NSData dataWithBytes:header length:sizeof(header)];
        [_peripheral writeValue:headerData forCharacteristic:_writeCharacteristic type:CBCharacteristicWriteWithResponse];
    } else if (_frameIndex == 1) {
        _awaitingAck = YES;
        [_peripheral writeValue:(NSData *)command[@"payload"] forCharacteristic:_writeCharacteristic type:CBCharacteristicWriteWithResponse];
    }
}

- (void)peripheral:(CBPeripheral *)peripheral didWriteValueForCharacteristic:(CBCharacteristic *)characteristic error:(nullable NSError *)error {
    if (!_running || peripheral != _peripheral || characteristic != _writeCharacteristic) return;
    if (error) {
        [self finishWithSuccess:NO message:[NSString stringWithFormat:@"Writing the Razer button binding failed: %@", error.localizedDescription]];
        return;
    }
    if (_frameIndex == 0) {
        _frameIndex = 1;
        [self sendCurrentFrame];
    }
    /// When writing the payload, wait for the vendor notification carrying the ACK.
}

- (void)peripheral:(CBPeripheral *)peripheral didUpdateValueForCharacteristic:(CBCharacteristic *)characteristic error:(nullable NSError *)error {
    if (!_running || peripheral != _peripheral || characteristic != _notifyCharacteristic) return;
    if (error) {
        [self finishWithSuccess:NO message:[NSString stringWithFormat:@"Receiving the Razer response failed: %@", error.localizedDescription]];
        return;
    }
    NSData *data = characteristic.value;
    if (data.length < 8 || !_awaitingAck) return;
    const uint8_t *bytes = data.bytes;
    if (bytes[0] != _currentRequestID) return; /// Unsolicited notification
    if (bytes[7] != 0x02) {
        [self finishWithSuccess:NO message:[NSString stringWithFormat:@"The Razer mouse rejected the button binding (status 0x%02x).", bytes[7]]];
        return;
    }

    _awaitingAck = NO;
    DDLogInfo("Razer BLE: configured %@", _commands[_commandIndex][@"name"]);
    _commandIndex++;
    _frameIndex = 0;
    if (_commandIndex >= _commands.count) {
        [self finishWithSuccess:YES message:@"Basilisk V3 X HyperSpeed side buttons are now configured. Front side button = Back (Button 4), back side button = Forward (Button 5), Hypershift/Sniper = F13 (Button 6)."];
        return;
    }
    NSUInteger generation = _generation;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.2 * NSEC_PER_SEC)), _queue, ^{
        if (self->_running && self->_generation == generation) [self sendCurrentFrame];
    });
}

#pragma mark - Completion

- (void)finishWithSuccess:(BOOL)success message:(NSString *)message {
    if (!_running) return;
    _running = NO;
    _awaitingAck = NO;
    _generation++;
    if (_central) {
        [_central stopScan];
        if (_peripheral && _peripheral.state != CBPeripheralStateDisconnected) {
            [_central cancelPeripheralConnection:_peripheral];
        }
    }
    _peripheral = nil;
    _writeCharacteristic = nil;
    _notifyCharacteristic = nil;
    _commands = nil;

    void (^completion)(BOOL, NSString *) = _completion;
    _completion = nil;
    if (success) {
        DDLogInfo("Razer BLE configuration succeeded: %@", message);
    } else {
        DDLogError("Razer BLE configuration failed: %@", message);
    }
    dispatch_async(dispatch_get_main_queue(), ^{
        if (completion) completion(success, message);
    });
}

@end
