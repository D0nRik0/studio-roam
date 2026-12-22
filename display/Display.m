#import "Display.h"
#import <Foundation/Foundation.h>
@interface SC : NSObject
+ (id)sharedManager;
- (NSArray *)devices;
- (NSArray *)connectedDevices;
- (void)connectToDevice:(id)d completion:(void (^)(void))c;
@end
#import <Cocoa/Cocoa.h>
#import <IOKit/IOKitLib.h>
BOOL roamUSB(void) {
  io_iterator_t it = 0;
  if (IOServiceGetMatchingServices(kIOMainPortDefault,
                                   IOServiceMatching("IOUSBHostDevice"),
                                   &it) != KERN_SUCCESS)
    return NO;
  BOOL found = NO;
  io_service_t service;
  while ((service = IOIteratorNext(it))) {
    NSString *product = CFBridgingRelease(IORegistryEntryCreateCFProperty(
        service, CFSTR("USB Product Name"), kCFAllocatorDefault, 0));
    NSNumber *vendor = CFBridgingRelease(IORegistryEntryCreateCFProperty(
        service, CFSTR("idVendor"), kCFAllocatorDefault, 0));
    IOObjectRelease(service);
    if (vendor.intValue == 0x05ac && [product hasPrefix:@"iPad"]) {
      found = YES;
      break;
    }
  }
  IOObjectRelease(it);
  return found;
}
#include "virtual.h"
@interface RoamDisplay : NSObject
@property(copy) NSString *name, *message;
@property(strong) SC *manager;
@property BOOL usb, manual, active;
@property double next;
@property int attempts;
@end
@implementation RoamDisplay
- (void)show:(NSString *)s {
  self.message = s;
}
- (void)tick {
  BOOL wired = roamUSB();
  if (!wired && self.usb && self.active)
    self.manual = YES;

  if (wired != self.usb) {
    self.usb = wired;
    self.next = 0;
    self.attempts = 0;
    if (wired)
      self.manual = NO;
    NSLog(@"USB iPad %@", wired ? @"attached" : @"absent");
  }

  SC *m = self.manager;
  if (![m respondsToSelector:@selector(connectedDevices)] ||
      ![m respondsToSelector:@selector(devices)] ||
      ![m respondsToSelector:@selector(connectToDevice:completion:)]) {
    [self show:@"Sidecar unavailable — open Displays"];
    return;
  }
  BOOL known = NO;
  for (id d in m.devices)
    if ([[d valueForKey:@"name"] isEqual:self.name])
      known = YES;
  if (known || self.active)
    maintain(wired || self.manual || self.active);
  for (id d in m.connectedDevices)
    if ([[d valueForKey:@"name"] isEqual:self.name]) {
      self.attempts = 0;
      self.next = 0;
      self.active = YES;
      [self show:wired ? @"Connected to iPad · USB detected"
                       : @"Connected to iPad · No USB detected"];
      return;
    }
  double now = NSProcessInfo.processInfo.systemUptime;
  if (self.active) {
    self.active = NO;
    self.next = now + 3;
  }
  if (!wired && !self.manual) {
    [self show:@"Waiting for an iPad USB cable"];
    return;
  }
  if (now < self.next) {
    [self show:@"Waiting for Sidecar to connect…"];
    return;
  }
  if (m.connectedDevices.count) {
    [self show:@"Another Sidecar session is active"];
    return;
  }
  for (id d in m.devices)
    if ([[d valueForKey:@"name"] isEqual:self.name]) {
      self.next = now + (self.attempts < 3 ? 12 : 45);
      self.attempts++;
      [self show:@"Connecting to iPad…"];
      [m connectToDevice:d
              completion:^{
              }];
      return;
    }
  [self show:@"Waiting for iPad — unlock or plug in"];
}
@end
static RoamDisplay *controller(void) {
  static RoamDisplay *instance;
  if (!instance)
    instance = [RoamDisplay new];
  if (!instance.manager) {
    [[NSBundle bundleWithPath:
                   @"/System/Library/PrivateFrameworks/SidecarCore.framework"]
        load];
    Class c = NSClassFromString(@"SidecarDisplayManager");
    if ([c respondsToSelector:@selector(sharedManager)])
      instance.manager = [c sharedManager];
  }
  return instance;
}
NSArray *roamTablets(void) {
  @try {
    SC *m = controller().manager;
    NSMutableOrderedSet *out = [NSMutableOrderedSet orderedSet];
    if ([m respondsToSelector:@selector(devices)]) {
      for (id dev in m.devices) {
        id name = [dev valueForKey:@"name"];
        if ([name isKindOfClass:NSString.class] && [name length])
          [out addObject:name];
      }
    }
    return out.array;
  } @catch (NSException *exception) {
    return @[];
  }
}
BOOL roamCompanion(void) { return screen != nil; }
NSString *roamTick(NSString *name, BOOL connectNow) {
  @try {
    RoamDisplay *d = controller();
    if (![d.name isEqual:name]) {
      d.name = name;
      d.active = NO;
      d.next = 0;
      d.attempts = 0;
      d.manual = NO;
    }
    if (connectNow) {
      d.manual = YES;
      d.next = 0;
      d.attempts = 0;
      d.usb = roamUSB();
    }
    [d tick];
    return d.message ?: @"Looking for iPad";
  } @catch (NSException *exception) {
    return @"Sidecar unavailable. Open Displays.";
  }
}
