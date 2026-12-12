/**
 * [INPUT]: 接收逻辑尺寸、缩放倍率、刷新率和持久序列号。
 * [OUTPUT]: OBDVirtualConnection 持有系统显示器并公开显示器编号。
 * [POS]: VirtualBridge 的唯一公开边界，将私有类型和异常留在 Objective-C 层。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>

NS_ASSUME_NONNULL_BEGIN

@interface OBDVirtualConnection : NSObject
@property (class, nonatomic, readonly) BOOL available;
@property (nonatomic, readonly) CGDirectDisplayID displayID;

- (instancetype)init NS_UNAVAILABLE;
+ (instancetype)new NS_UNAVAILABLE;
- (nullable instancetype)initWithName:(NSString *)name
                               serial:(uint32_t)serial
                                width:(uint32_t)width
                               height:(uint32_t)height
                                hiDPI:(BOOL)hiDPI
                          refreshRate:(double)refreshRate
                                error:(NSError **)error NS_SWIFT_NAME(init(name:serial:width:height:hiDPI:refreshRate:));
@end

NS_ASSUME_NONNULL_END
