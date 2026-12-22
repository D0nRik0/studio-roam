@interface VD : NSObject
@property unsigned vendorID, productID, serialNum, maxPixelsWide, maxPixelsHigh,
    hiDPI;
@property CGSize sizeInMillimeters;
@property(copy) NSString *name;
@property(strong) dispatch_queue_t queue;
@property(copy) NSArray *modes;
@property(readonly) unsigned displayID;
- (instancetype)initWithWidth:(unsigned)w
                       height:(unsigned)h
                  refreshRate:(double)r;
- (instancetype)initWithDescriptor:(id)d;
- (BOOL)applySettings:(id)s;
@end
static VD *screen;
static void maintain(BOOL wired) {
  if (!wired) {
    screen = nil;
    return;
  }
  if (!screen) {
    @try {
      VD *d = [NSClassFromString(@"CGVirtualDisplayDescriptor") new];
      d.name = @"iPad Companion";
      d.vendorID = 0xf1da;
      d.productID = 436;
      d.serialNum = 366;
      d.queue = dispatch_get_main_queue();
      d.sizeInMillimeters = CGSizeMake(263, 197);
      d.maxPixelsWide = 2732;
      d.maxPixelsHigh = 2048;
      VD *mode = [(VD *)[NSClassFromString(@"CGVirtualDisplayMode") alloc]
          initWithWidth:1366
                 height:1024
            refreshRate:60.0];
      if (!mode)
        return;
      VD *s = [NSClassFromString(@"CGVirtualDisplaySettings") new];
      s.hiDPI = 1;
      s.modes = @[ mode ];
      VD *v = [(VD *)[NSClassFromString(@"CGVirtualDisplay") alloc]
          initWithDescriptor:d];
      if ([v applySettings:s]) {
        screen = v;
        NSLog(@"Companion display %u", v.displayID);
      }
    } @catch (NSException *e) {
      NSLog(@"Display unavailable %@", e.name);
    }
    return;
  }
  CGDirectDisplayID ids[16], pad = 0, other = 0, v = screen.displayID;
  uint32_t n = 0;
  CGGetOnlineDisplayList(16, ids, &n);
  for (int i = 0; i < n; i++) {
    unsigned x = ids[i];
    if (x == v)
      continue;
    if (CGDisplayVendorNumber(x) == 1633775724 &&
        CGDisplayModelNumber(x) == 1766875492)
      pad = x;
    else if (CGDisplayIsActive(x))
      other = x;
  }
  unsigned target = pad ?: other;
  if (!target || !CGDisplayIsOnline(v) ||
      CGDisplayMirrorsDisplay(v) == target ||
      CGDisplayMirrorsDisplay(target) == v)
    return;
  if (CGDisplayMirrorsDisplay(target))
    target = CGDisplayMirrorsDisplay(target);
  if (CGDisplayMirrorsDisplay(v) == target)
    return;
  CGDisplayConfigRef config = NULL;
  if (CGBeginDisplayConfiguration(&config))
    return;
  CGError e = CGConfigureDisplayMirrorOfDisplay(config, v, target);
  if (e)
    CGCancelDisplayConfiguration(config);
  else
    e = CGCompleteDisplayConfiguration(config, kCGConfigureForSession);
  NSLog(@"Companion %u mirroring %u result %d", v, target, e);
}
