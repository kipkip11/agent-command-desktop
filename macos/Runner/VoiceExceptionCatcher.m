#import "VoiceExceptionCatcher.h"

BOOL HQTryCatchObjCException(void (NS_NOESCAPE ^block)(void), NSError * _Nullable * _Nullable error) {
    @try {
        block();
        return YES;
    } @catch (NSException *exception) {
        if (error != NULL) {
            NSMutableDictionary *userInfo = [NSMutableDictionary dictionary];
            userInfo[NSLocalizedDescriptionKey] = exception.reason ?: exception.name ?: @"Objective-C audio exception";
            userInfo[@"NSExceptionName"] = exception.name ?: @"NSException";
            *error = [NSError errorWithDomain:@"com.hoangquoc.voice.objc_exception"
                                         code:1001
                                     userInfo:userInfo];
        }
        return NO;
    }
}
