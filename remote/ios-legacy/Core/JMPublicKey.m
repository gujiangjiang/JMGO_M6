#import "JMCapture.h"

// Same Android RSAPublicKey serialization as remote/ios/.../ADBIdentity.swift.
// Input is Security.framework's PKCS#1 public key, 2048 bits, exponent 65537.
NSData *JMAndroidPublicKey(NSData *der) {
    const uint8_t *p = der.bytes;
    if (der.length != 270 || memcmp(p,"\x30\x82\x01\x0a\x02\x82\x01\x01\0",9) ||
        memcmp(p+265,"\x02\x03\x01\0\x01",5) || !(p[9]&128) || !(p[264]&1)) return nil;
    uint32_t words[131] = {64};
    uint32_t *n = words+2, *rr = words+66;
    for (int i=0; i<256; i++) ((uint8_t *)n)[i] = p[264-i];
    uint32_t inverse = 1;
    for (int i=0; i<5; i++) inverse *= 2-inverse*n[0];
    words[1] = 0-inverse;
    rr[0] = 1;
    for (int bit=0; bit<4096; bit++) {
        uint32_t carry = 0;
        for (int i=0; i<64; i++) {
            uint32_t high = rr[i] >> 31;
            rr[i] = (rr[i] << 1) | carry;
            carry = high;
        }
        int j=63;
        while (j>0 && rr[j] == n[j]) j--;
        if (carry || rr[j] >= n[j]) {
            uint64_t borrow = 0;
            for (int i=0; i<64; i++) {
                uint64_t diff = (uint64_t)rr[i]-n[i]-borrow;
                rr[i] = (uint32_t)diff;
                borrow = diff >> 63;
            }
        }
    }
    words[130] = 65537;
    // NSData's public Base64 API requires iOS 7.
    static const char alphabet[] = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
    const uint8_t *bytes = (const uint8_t *)words;
    char text[700];
    for (unsigned i=0, k=0; i<sizeof words; i+=3) {
        unsigned x = bytes[i] << 16 | bytes[i+1] << 8; // 524 = 174 triples + 2
        if (i+2 < sizeof words) x |= bytes[i+2];
        text[k++] = alphabet[x >> 18]; text[k++] = alphabet[(x >> 12) & 63];
        text[k++] = alphabet[(x >> 6) & 63]; text[k++] = i+2 < sizeof words ? alphabet[x & 63] : '=';
    }
    NSMutableData *message = [NSMutableData dataWithBytes:text length:sizeof text];
    static const char suffix[] = " jmgo@classic";
    [message appendBytes:suffix length:sizeof suffix];
    return message;
}
