/**
 * [INPUT]: 依赖 CoreGraphics 运行时提供的虚拟屏幕类和 Objective-C 方法签名。
 * [OUTPUT]: 校验创建能力，返回持有系统显示器的连接或可展示的 NSError。
 * [POS]: 隔离非公开接口。VirtualStore 释放连接时，系统回收对应的屏幕。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
#import "VirtualBridge.h"
#import <objc/runtime.h>

// MARK: - 用编译器生成的协议签名核对系统方法，避免链接私有类。

@protocol OBDDescriptor
- (void)setName:(NSString *)name;
- (void)setQueue:(dispatch_queue_t)queue;
- (void)setVendorID:(uint32_t)vendor;
- (void)setProductID:(uint32_t)product;
- (void)setSerialNumber:(uint32_t)serial;
- (void)setMaxPixelsWide:(uint32_t)width;
- (void)setMaxPixelsHigh:(uint32_t)height;
- (void)setSizeInMillimeters:(CGSize)size;
- (void)setWhitePoint:(CGPoint)point;
- (void)setRedPrimary:(CGPoint)point;
- (void)setGreenPrimary:(CGPoint)point;
- (void)setBluePrimary:(CGPoint)point;
@end

@protocol OBDMode
- (instancetype)initWithWidth:(uint32_t)width height:(uint32_t)height refreshRate:(double)hz;
@end

@protocol OBDSettings
- (void)setHiDPI:(uint32_t)hiDPI;
- (void)setModes:(NSArray *)modes;
@end

@protocol OBDDisplay
- (instancetype)initWithDescriptor:(id)descriptor;
- (BOOL)applySettings:(id)settings;
- (CGDirectDisplayID)displayID;
@end

static BOOL Matches(Class cls, Protocol *contract) {
    if (!cls) return NO;
    unsigned int count = 0;
    struct objc_method_description *methods = protocol_copyMethodDescriptionList(contract, YES, YES, &count);
    BOOL matches = count > 0;
    for (unsigned int i = 0; i < count && matches; i++) {
        Method implementation = class_getInstanceMethod(cls, methods[i].name);
        matches = implementation && !strcmp(method_getTypeEncoding(implementation), methods[i].types);
    }
    free(methods);
    return matches;
}

static id Failure(NSError **error, NSString *reason) {
    if (error) {
        *error = [NSError errorWithDomain:@"OpenBetterDisplay.Virtual" code:1
                                  userInfo:@{NSLocalizedDescriptionKey: reason}];
    }
    return nil;
}

// MARK: - 连接只持有一个显示器。构造失败时释放临时对象。

@implementation OBDVirtualConnection {
    id<OBDDisplay> _display;
}

+ (BOOL)available {
    return Matches(NSClassFromString(@"CGVirtualDisplayDescriptor"), @protocol(OBDDescriptor))
        && Matches(NSClassFromString(@"CGVirtualDisplayMode"), @protocol(OBDMode))
        && Matches(NSClassFromString(@"CGVirtualDisplaySettings"), @protocol(OBDSettings))
        && Matches(NSClassFromString(@"CGVirtualDisplay"), @protocol(OBDDisplay));
}

- (instancetype)initWithName:(NSString *)name serial:(uint32_t)serial
                       width:(uint32_t)width height:(uint32_t)height
                       hiDPI:(BOOL)hiDPI refreshRate:(double)refreshRate error:(NSError **)error {
    self = [super init];
    if (!self) return nil;
    if (!self.class.available) return Failure(error, @"此版 macOS 的虚拟显示器接口不兼容。");

    @try {
        id<OBDDescriptor> descriptor = [NSClassFromString(@"CGVirtualDisplayDescriptor") new];
        [descriptor setName:name];
        [descriptor setQueue:dispatch_get_main_queue()];
        [descriptor setVendorID:0x3C44]; // OBD
        [descriptor setProductID:1];
        [descriptor setSerialNumber:serial];
        uint32_t scale = hiDPI ? 2 : 1;
        [descriptor setMaxPixelsWide:width * scale];
        [descriptor setMaxPixelsHigh:height * scale];
        // 逻辑密度为 110 点/英寸。缩放仅改变渲染像素数。
        [descriptor setSizeInMillimeters:CGSizeMake(width * 25.4 / 110, height * 25.4 / 110)];
        [descriptor setWhitePoint:CGPointMake(0.3127, 0.3290)];
        [descriptor setRedPrimary:CGPointMake(0.64, 0.33)];
        [descriptor setGreenPrimary:CGPointMake(0.30, 0.60)];
        [descriptor setBluePrimary:CGPointMake(0.15, 0.06)];

        id<OBDMode> mode = [(id<OBDMode>)[NSClassFromString(@"CGVirtualDisplayMode") alloc]
                             initWithWidth:width height:height refreshRate:refreshRate];
        if (!mode) return Failure(error, @"系统不支持这个分辨率或刷新率。");
        id<OBDSettings> settings = [NSClassFromString(@"CGVirtualDisplaySettings") new];
        [settings setHiDPI:scale - 1];
        [settings setModes:@[mode]];

        _display = [(id<OBDDisplay>)[NSClassFromString(@"CGVirtualDisplay") alloc] initWithDescriptor:descriptor];
        if (!_display) return Failure(error, @"系统拒绝创建虚拟显示器。请检查已连接的屏幕数量。");
        if (![_display applySettings:settings] || !_display.displayID) {
            return Failure(error, @"系统拒绝此模式。请降低分辨率或刷新率后重试。");
        }
        _displayID = _display.displayID;
        return self;
    } @catch (NSException *exception) {
        return Failure(error, @"系统无法配置这台虚拟显示器。请检查 macOS 版本或更换模式。");
    }
}
@end
