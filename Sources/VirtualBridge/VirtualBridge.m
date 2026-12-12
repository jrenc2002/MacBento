/**
 * [INPUT]: 依赖 CoreGraphics 运行时提供的虚拟屏幕类和 Objective-C 方法签名。
 * [OUTPUT]: 按 Swift 传入的物理宽高创建屏幕，一次提交全部模式并返回连接或 NSError。
 * [POS]: 隔离非公开接口。VirtualStore 释放连接时，系统回收对应的屏幕。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
#import "VirtualBridge.h"
#import <objc/runtime.h>

// MARK: - 用编译器生成的协议签名核对系统方法，避免链接私有类。

@protocol OTLDescriptor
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

@protocol OTLMode
- (instancetype)initWithWidth:(uint32_t)width height:(uint32_t)height refreshRate:(double)hz;
@end

@protocol OTLSettings
- (void)setHiDPI:(uint32_t)hiDPI;
- (void)setModes:(NSArray *)modes;
@end

@protocol OTLDisplay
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
        *error = [NSError errorWithDomain:@"OpenTools.Virtual" code:1
                                  userInfo:@{NSLocalizedDescriptionKey: reason}];
    }
    return nil;
}

// MARK: - 每个模式独立指定逻辑尺寸和刷新率。

@implementation OTLVirtualMode
- (instancetype)initWithWidth:(uint32_t)width height:(uint32_t)height refreshRate:(double)refreshRate {
    self = [super init];
    if (self) {
        _width = width;
        _height = height;
        _refreshRate = refreshRate;
    }
    return self;
}
@end

// MARK: - 一个显示器支持多种模式。全部模式就绪后才申请系统连接。

@implementation OTLVirtualConnection {
    id<OTLDisplay> _display;
}

+ (BOOL)available {
    return Matches(NSClassFromString(@"CGVirtualDisplayDescriptor"), @protocol(OTLDescriptor))
        && Matches(NSClassFromString(@"CGVirtualDisplayMode"), @protocol(OTLMode))
        && Matches(NSClassFromString(@"CGVirtualDisplaySettings"), @protocol(OTLSettings))
        && Matches(NSClassFromString(@"CGVirtualDisplay"), @protocol(OTLDisplay));
}

- (instancetype)initWithName:(NSString *)name serial:(uint32_t)serial modes:(NSArray<OTLVirtualMode *> *)modes
                       hiDPI:(BOOL)hiDPI millimeters:(CGSize)millimeters error:(NSError **)error {
    self = [super init];
    if (!self) return nil;
    if (!modes.count) return Failure(error, @"请至少提供一个显示模式。");
    if (!isfinite(millimeters.width) || !isfinite(millimeters.height) ||
        millimeters.width <= 0 || millimeters.height <= 0) {
        return Failure(error, @"虚拟显示器的物理尺寸无效。");
    }
    if (!self.class.available) return Failure(error, @"此版 macOS 的虚拟显示器接口不兼容。");

    @try {
        uint32_t scale = hiDPI ? 2 : 1;
        uint32_t maxWidth = 0;
        uint32_t maxHeight = 0;
        NSMutableArray *systemModes = [NSMutableArray arrayWithCapacity:modes.count];
        for (OTLVirtualMode *value in modes) {
            if (!value.width || !value.height || value.width > UINT32_MAX / scale ||
                value.height > UINT32_MAX / scale || !isfinite(value.refreshRate) || value.refreshRate <= 0) {
                return Failure(error, @"显示模式的尺寸或刷新率无效。");
            }
            maxWidth = MAX(maxWidth, value.width);
            maxHeight = MAX(maxHeight, value.height);
            id<OTLMode> mode = [(id<OTLMode>)[NSClassFromString(@"CGVirtualDisplayMode") alloc]
                                initWithWidth:value.width height:value.height refreshRate:value.refreshRate];
            if (!mode) return Failure(error, @"系统不支持这个分辨率或刷新率。");
            [systemModes addObject:mode];
        }
        id<OTLDescriptor> descriptor = [NSClassFromString(@"CGVirtualDisplayDescriptor") new];
        [descriptor setName:name];
        [descriptor setQueue:dispatch_get_main_queue()];
        [descriptor setVendorID:0x3C44]; // 保留初版虚拟屏的厂商编号
        [descriptor setProductID:1];
        [descriptor setSerialNumber:serial];
        [descriptor setMaxPixelsWide:maxWidth * scale];
        [descriptor setMaxPixelsHigh:maxHeight * scale];
        [descriptor setSizeInMillimeters:millimeters];
        [descriptor setWhitePoint:CGPointMake(0.3127, 0.3290)];
        [descriptor setRedPrimary:CGPointMake(0.64, 0.33)];
        [descriptor setGreenPrimary:CGPointMake(0.30, 0.60)];
        [descriptor setBluePrimary:CGPointMake(0.15, 0.06)];

        id<OTLSettings> settings = [NSClassFromString(@"CGVirtualDisplaySettings") new];
        [settings setHiDPI:scale - 1];
        [settings setModes:systemModes];

        _display = [(id<OTLDisplay>)[NSClassFromString(@"CGVirtualDisplay") alloc] initWithDescriptor:descriptor];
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
