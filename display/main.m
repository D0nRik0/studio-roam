#import <Foundation/Foundation.h>
@interface SC : NSObject
+ (id)sharedManager;
- (NSArray *)devices;
- (NSArray *)connectedDevices;
- (void)connectToDevice:(id)d completion:(void (^)(void))c;
@end
#import <Cocoa/Cocoa.h>
#import <IOKit/IOKitLib.h>
static BOOL usbPad(void) {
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
@interface Delegate : NSObject <NSApplicationDelegate>
@property(strong) NSStatusItem *item;
@property(strong) NSMenuItem *status, *toggle;
@property(strong) SC *manager;
@property BOOL paused, usb, manual, active;
@property double next;
@property int attempts;
@end
@implementation Delegate
- (void)show:(NSString *)s {
  if (![s isEqual:self.status.title]) {
    self.status.title = s;
    self.item.button.toolTip = s;
    self.item.button.title = [s hasPrefix:@"Connected"] ? @"iPad ✓"
                             : self.paused              ? @"iPad ‖"
                                                        : @"iPad …";
    NSLog(@"%@", s);
  }
}
- (void)tick {
  BOOL wired = usbPad();
  if (!wired && self.usb && self.active && !self.paused)
    self.manual = YES;
  maintain(wired || self.manual || self.active);
  if (wired != self.usb) {
    self.usb = wired;
    self.next = 0;
    self.attempts = 0;
    if (wired)
      self.manual = NO;
    NSLog(@"USB iPad %@", wired ? @"attached" : @"absent");
  }
  if (self.paused)
    return;
  SC *m = self.manager;
  if (![m respondsToSelector:@selector(connectedDevices)] ||
      ![m respondsToSelector:@selector(devices)] ||
      ![m respondsToSelector:@selector(connectToDevice:completion:)]) {
    [self show:@"Sidecar unavailable — open Displays"];
    return;
  }
  for (id d in m.connectedDevices)
    if ([[d valueForKey:@"name"]
            isEqual:[NSBundle.mainBundle
                        objectForInfoDictionaryKey:@"TabletName"]]) {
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
    if ([[d valueForKey:@"name"]
            isEqual:[NSBundle.mainBundle
                        objectForInfoDictionaryKey:@"TabletName"]]) {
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
- (void)retry:(id)sender {
  NSLog(@"Connect requested");
  self.manual = YES;
  self.paused = NO;
  self.toggle.title = @"Pause automatic reconnect";
  self.next = 0;
  self.attempts = 0;
  [self tick];
}
- (void)pauseAction:(id)sender {
  if (self.paused) {
    [self retry:nil];
    return;
  }
  self.manual = NO;
  self.paused = YES;
  self.toggle.title = @"Resume automatic reconnect";
  [self show:@"Automatic reconnect paused"];
}
- (void)displays:(id)sender {
  [NSWorkspace.sharedWorkspace
      openURL:[NSURL URLWithString:@"x-apple.systempreferences:com.apple."
                                   @"Displays-Settings.extension"]];
}
- (BOOL)applicationShouldHandleReopen:(NSApplication *)app
                    hasVisibleWindows:(BOOL)flag {
  [self retry:nil];
  return YES;
}
- (void)applicationDidFinishLaunching:(NSNotification *)note {
  [[NSBundle
      bundleWithPath:@"/System/Library/PrivateFrameworks/SidecarCore.framework"]
      load];
  Class c = NSClassFromString(@"SidecarDisplayManager");
  if ([c respondsToSelector:@selector(sharedManager)])
    self.manager = [c sharedManager];
  self.item = [NSStatusBar.systemStatusBar
      statusItemWithLength:NSVariableStatusItemLength];
  NSMenu *menu = [NSMenu new];
  self.status = [menu addItemWithTitle:@"iPad Screen"
                                action:nil
                         keyEquivalent:@""];
  [menu addItem:NSMenuItem.separatorItem];
  [menu addItemWithTitle:@"Connect now (allow wireless)"
                  action:@selector(retry:)
           keyEquivalent:@""]
      .target = self;
  self.toggle = [menu addItemWithTitle:@"Pause automatic reconnect"
                                action:@selector(pauseAction:)
                         keyEquivalent:@""];
  self.toggle.target = self;
  [menu addItemWithTitle:@"Display Settings…"
                  action:@selector(displays:)
           keyEquivalent:@""]
      .target = self;
  [menu addItem:NSMenuItem.separatorItem];
  [menu addItemWithTitle:@"Quit iPad Screen"
                  action:@selector(terminate:)
           keyEquivalent:@"q"]
      .target = NSApp;
  self.item.menu = menu;
  self.manual = [NSProcessInfo.processInfo.arguments
      containsObject:@"--continue-wireless"];
  [self tick];
  [NSTimer scheduledTimerWithTimeInterval:3
                                  repeats:YES
                                    block:^(NSTimer *t) {
                                      [self tick];
                                    }];
}
@end
int main(int argc, char **argv) {
  @autoreleasepool {
    if (argc > 1 && !strcmp(argv[1], "--probe")) {
      puts(usbPad() ? "USB present" : "USB absent");
      return 0;
    }
    NSApplication *a = [NSApplication sharedApplication];
    Delegate *d = [Delegate new];
    a.delegate = d;
    [a run];
    return 0;
  }
}
