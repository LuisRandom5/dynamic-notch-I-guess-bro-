// Un monitor de mentiras, para probar la isla sin tener uno. macOS lo trata como uno de verdad y se quita solo.
//   clang -fobjc-arc -framework AppKit -framework CoreGraphics scripts/monitor_de_prueba.m -o /tmp/monitor_de_prueba
//   /tmp/monitor_de_prueba <segundos> [ancho] [alto] [retina 1|0]
// Queda a la derecha de una Mac de 1470 pt de ancho. Usa clases privadas de CoreGraphics: sólo para pruebas, nunca en la app.
#import <AppKit/AppKit.h>
@interface CGVirtualDisplayDescriptor : NSObject
@property(retain) dispatch_queue_t queue; @property(retain) NSString *name;
@property unsigned int maxPixelsWide, maxPixelsHigh, serialNum, productID, vendorID;
@property CGSize sizeInMillimeters; @property CGPoint redPrimary, greenPrimary, bluePrimary, whitePoint;
@property(copy) void (^terminationHandler)(id, id);
@end
@interface CGVirtualDisplayMode : NSObject
- (instancetype)initWithWidth:(unsigned)w height:(unsigned)h refreshRate:(double)r;
@end
@interface CGVirtualDisplaySettings : NSObject
@property unsigned int hiDPI; @property(retain) NSArray *modes;
@end
@interface CGVirtualDisplay : NSObject
- (instancetype)initWithDescriptor:(CGVirtualDisplayDescriptor*)d;
- (BOOL)applySettings:(CGVirtualDisplaySettings*)s;
@property(readonly) unsigned int displayID;
@end
int main(int c, char**v){ @autoreleasepool {
 int secs=atoi(v[1]); unsigned w=c>2?atoi(v[2]):1920, h=c>3?atoi(v[3]):1080, hi=c>4?atoi(v[4]):1;
 CGVirtualDisplayDescriptor *d=[NSClassFromString(@"CGVirtualDisplayDescriptor") new];
 d.queue=dispatch_get_main_queue(); d.name=@"Monitor de prueba"; d.maxPixelsWide=w*2; d.maxPixelsHigh=h*2;
 d.sizeInMillimeters=CGSizeMake(597,336); d.serialNum=1; d.productID=0x1000+w; d.vendorID=0x3456;
 d.redPrimary=CGPointMake(.68,.32); d.greenPrimary=CGPointMake(.265,.69); d.bluePrimary=CGPointMake(.15,.06); d.whitePoint=CGPointMake(.3127,.329);
 CGVirtualDisplay *x=[[NSClassFromString(@"CGVirtualDisplay") alloc] initWithDescriptor:d];
 CGVirtualDisplaySettings *s=[NSClassFromString(@"CGVirtualDisplaySettings") new]; s.hiDPI=hi;
 Class M=NSClassFromString(@"CGVirtualDisplayMode");
 s.modes=hi?@[[[M alloc] initWithWidth:w*2 height:h*2 refreshRate:60],[[M alloc] initWithWidth:w height:h refreshRate:60]]:@[[[M alloc] initWithWidth:w height:h refreshRate:60]];
 BOOL ok=[x applySettings:s]; 
 CFArrayRef ms=CGDisplayCopyAllDisplayModes(x.displayID,(__bridge CFDictionaryRef)@{(__bridge id)kCGDisplayShowDuplicateLowResolutionModes:@YES});
 for(long i=0;ms&&i<CFArrayGetCount(ms);i++){CGDisplayModeRef m=(CGDisplayModeRef)CFArrayGetValueAtIndex(ms,i); if(CGDisplayModeGetWidth(m)==w&&CGDisplayModeGetPixelWidth(m)==w*2){CGDisplayConfigRef c;CGBeginDisplayConfiguration(&c);CGConfigureDisplayWithDisplayMode(c,x.displayID,m,NULL);CGConfigureDisplayOrigin(c,x.displayID,1470,0);CGCompleteDisplayConfiguration(c,kCGConfigureForAppOnly);break;}}
 printf("%d id %u\n",ok,x.displayID); fflush(stdout);
 dispatch_after(dispatch_time(0,secs*NSEC_PER_SEC),dispatch_get_main_queue(),^{exit(0);});
 dispatch_main(); } }
