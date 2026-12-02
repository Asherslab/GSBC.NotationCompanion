#import "CSyphonShim.h"
#import <dlfcn.h>

// The subset of SyphonMetalServer we call. Declared here so no link-time dependency on Syphon is needed.
@interface CSyphonMetalServerAPI : NSObject
- (id)initWithName:(nullable NSString *)name device:(id<MTLDevice>)device options:(nullable NSDictionary *)options;
- (void)publishFrameTexture:(id<MTLTexture>)texture onCommandBuffer:(id<MTLCommandBuffer>)commandBuffer imageRegion:(NSRect)region flipped:(BOOL)flipped;
@property (readonly) BOOL hasClients;
- (void)stop;
@end

NSString *CSyphonLoad(NSArray<NSString *> *paths) {
    if (NSClassFromString(@"SyphonMetalServer")) return @"(already loaded)";
    for (NSString *p in paths) {
        NSString *bin = [p stringByAppendingPathComponent:@"Syphon"];
        if (![[NSFileManager defaultManager] fileExistsAtPath:bin]) continue;
        if (dlopen(bin.fileSystemRepresentation, RTLD_NOW | RTLD_LOCAL) && NSClassFromString(@"SyphonMetalServer")) return p;
    }
    return nil;
}

NSArray<NSString *> *CSyphonServerNames(void) {
    Class dir = NSClassFromString(@"SyphonServerDirectory");
    if (!dir) return @[];
    id shared = [dir performSelector:@selector(sharedDirectory)];
    NSArray<NSDictionary *> *servers = [shared valueForKey:@"servers"];
    NSMutableArray *out = [NSMutableArray array];
    for (NSDictionary *d in servers) {
        [out addObject:[NSString stringWithFormat:@"%@: %@", d[@"SyphonServerDescriptionAppNameKey"] ?: @"?", d[@"SyphonServerDescriptionNameKey"] ?: @""]];
    }
    return out;
}

@implementation CSyphonServer {
    CSyphonMetalServerAPI *_server;
}

- (instancetype)initWithName:(NSString *)name device:(id<MTLDevice>)device {
    Class cls = NSClassFromString(@"SyphonMetalServer");
    if (!cls) return nil;
    if ((self = [super init])) {
        _server = [(CSyphonMetalServerAPI *)[cls alloc] initWithName:name device:device options:nil];
        if (!_server) return nil;
    }
    return self;
}

- (void)publishTexture:(id<MTLTexture>)texture commandBuffer:(id<MTLCommandBuffer>)commandBuffer {
    // Our textures are filled top row first, which Syphon treats as flipped.
    [_server publishFrameTexture:texture onCommandBuffer:commandBuffer
                     imageRegion:NSMakeRect(0, 0, texture.width, texture.height) flipped:YES];
}

- (BOOL)hasClients { return _server.hasClients; }
- (void)stop { [_server stop]; }
- (void)dealloc { [_server stop]; }
@end
