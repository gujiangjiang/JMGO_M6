#import "JMKeychain.h"
#import <Security/Security.h>

// Security.framework APIs available on iOS 6. The private key never leaves Keychain.
@implementation JMKeychain
static NSData *tag(BOOL pub) {
    NSString *name = pub ? @"com.gujiangjiang.JMGOClassic.adb.pub" : @"com.gujiangjiang.JMGOClassic.adb.key";
    return [name dataUsingEncoding:NSUTF8StringEncoding];
}
static NSDictionary *attributes(BOOL pub) {
    return @{(__bridge id)kSecAttrIsPermanent:@YES, (__bridge id)kSecAttrApplicationTag:tag(pub),
        (__bridge id)kSecAttrAccessible:(__bridge id)kSecAttrAccessibleWhenUnlockedThisDeviceOnly};
}
static NSDictionary *query(BOOL pub) {
    return @{(__bridge id)kSecClass:(__bridge id)kSecClassKey,
        (__bridge id)kSecAttrKeyType:(__bridge id)kSecAttrKeyTypeRSA,
        (__bridge id)kSecAttrApplicationTag:tag(pub),
        (__bridge id)(pub ? kSecReturnData : kSecReturnRef):@YES};
}
- (NSData *)signature:(NSData *)token {
    if (token.length != 20) return nil;
    SecKeyRef key = NULL;
    @synchronized ([JMKeychain class]) {
        CFTypeRef item = NULL;
        OSStatus status = SecItemCopyMatching((__bridge CFDictionaryRef)query(NO),&item);
        if (status == errSecSuccess) key = (SecKeyRef)item;
        else if (status == errSecItemNotFound) {
            NSDictionary *options = @{(__bridge id)kSecAttrKeyType:(__bridge id)kSecAttrKeyTypeRSA,
                (__bridge id)kSecAttrKeySizeInBits:@2048, (__bridge id)kSecPrivateKeyAttrs:attributes(NO),
                (__bridge id)kSecPublicKeyAttrs:attributes(YES)};
            SecKeyRef pub = NULL;
            status = SecKeyGeneratePair((__bridge CFDictionaryRef)options,&pub,&key);
            if (pub) CFRelease(pub);
        }
        if (status != errSecSuccess || !key) return nil;
    }
    uint8_t signature[256]; size_t length = sizeof signature;
    OSStatus result = SecKeyRawSign(key,kSecPaddingPKCS1SHA1,token.bytes,token.length,signature,&length);
    CFRelease(key);
    return result == errSecSuccess && length == sizeof signature ? [NSData dataWithBytes:signature length:length] : nil;
}
- (NSData *)publicMessage {
    CFTypeRef item = NULL;
    if (SecItemCopyMatching((__bridge CFDictionaryRef)query(YES),&item) != errSecSuccess || !item) return nil;
    NSData *der = CFBridgingRelease(item);
    return JMAndroidPublicKey(der);
}
@end
