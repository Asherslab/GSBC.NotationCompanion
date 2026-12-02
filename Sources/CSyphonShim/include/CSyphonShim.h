// Thin Objective-C shim over SyphonMetalServer, resolved at runtime (dlopen + NSClassFromString),
// so the package builds without Syphon and runs without it (Syphon output just reports unavailable).
#pragma once
#import <Foundation/Foundation.h>
#import <Metal/Metal.h>

NS_ASSUME_NONNULL_BEGIN

/// Loads Syphon.framework from the first path that exists. Returns the path used, or nil.
NSString *_Nullable CSyphonLoad(NSArray<NSString *> *frameworkPaths);

/// Names of Syphon servers currently visible ("App: Server"), for checking output. Requires CSyphonLoad first.
NSArray<NSString *> *CSyphonServerNames(void);

/// A Syphon server publishing Metal textures.
@interface CSyphonServer : NSObject
- (nullable instancetype)initWithName:(NSString *)name device:(id<MTLDevice>)device;
- (void)publishTexture:(id<MTLTexture>)texture commandBuffer:(id<MTLCommandBuffer>)commandBuffer;
@property (readonly) BOOL hasClients;
- (void)stop;
@end

NS_ASSUME_NONNULL_END
