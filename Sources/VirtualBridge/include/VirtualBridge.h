/**
 * [INPUT]: 接收多个逻辑尺寸和刷新率，以及共享的缩放倍率和持久序列号。
 * [OUTPUT]: OBDVirtualMode 传递首选和附加模式。OBDVirtualConnection 持有一个系统显示器。
 * [POS]: VirtualBridge 的唯一公开边界，将私有类型和异常留在 Objective-C 层。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>

NS_ASSUME_NONNULL_BEGIN

@interface OBDVirtualMode : NSObject
@property (nonatomic, readonly) uint32_t width;
@property (nonatomic, readonly) uint32_t height;
@property (nonatomic, readonly) double refreshRate;
- (instancetype)initWithWidth:(uint32_t)width height:(uint32_t)height refreshRate:(double)refreshRate;
@end

@interface OBDVirtualConnection : NSObject
@property (class, nonatomic, readonly) BOOL available;
@property (nonatomic, readonly) CGDirectDisplayID displayID;

- (instancetype)init NS_UNAVAILABLE;
+ (instancetype)new NS_UNAVAILABLE;
- (nullable instancetype)initWithName:(NSString *)name
                               serial:(uint32_t)serial
                                modes:(NSArray<OBDVirtualMode *> *)modes
                                hiDPI:(BOOL)hiDPI
                                error:(NSError **)error NS_SWIFT_NAME(init(name:serial:modes:hiDPI:));
@end

NS_ASSUME_NONNULL_END
