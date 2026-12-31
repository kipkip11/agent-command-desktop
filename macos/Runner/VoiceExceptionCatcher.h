#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// Safely executes an Objective-C block and converts any thrown NSException
/// (such as AVAudioEngineGraph::InstallTapOnNode) into an NSError so Swift
/// callers never crash with SIGABRT.
BOOL HQTryCatchObjCException(void (NS_NOESCAPE ^block)(void), NSError * _Nullable * _Nullable error);

NS_ASSUME_NONNULL_END
