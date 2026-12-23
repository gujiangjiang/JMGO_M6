import Foundation
import Security

/// Legacy Android adbd expects an RSA signature over its existing 20-byte digest.
struct ADBIdentity {
    private let key: SecKey
    private static let lock = NSLock()

    init() throws {
        Self.lock.lock(); defer { Self.lock.unlock() }
        let tag = Data("com.gujiangjiang.jmgo.adb.v1".utf8)
        let query: [CFString: Any] = [kSecClass: kSecClassKey, kSecAttrKeyType: kSecAttrKeyTypeRSA,
            kSecAttrKeyClass: kSecAttrKeyClassPrivate, kSecAttrApplicationTag: tag, kSecReturnRef: true]
        var item: CFTypeRef?
        let result = SecItemCopyMatching(query as CFDictionary, &item)
        if result == errSecSuccess, let item { key = item as! SecKey; return }
        let options: [CFString: Any] = [kSecAttrKeyType: kSecAttrKeyTypeRSA, kSecAttrKeySizeInBits: 2048,
            kSecPrivateKeyAttrs: [kSecAttrIsPermanent: true, kSecAttrApplicationTag: tag,
                kSecAttrAccessible: kSecAttrAccessibleWhenUnlockedThisDeviceOnly] as [CFString: Any]]
        guard result == errSecItemNotFound, let created = SecKeyCreateRandomKey(options as CFDictionary, nil)
        else { throw ADBError.identity }
        key = created
    }

    func sign(_ token: Data) throws -> Data {
        guard token.count == 20, let signature = SecKeyCreateSignature(key, .rsaSignatureDigestPKCS1v15SHA1,
            token as CFData, nil) else { throw ADBError.identity }
        return signature as Data
    }

    func publicMessage() throws -> Data {
        guard let pub = SecKeyCopyPublicKey(key), let external = SecKeyCopyExternalRepresentation(pub, nil)
        else { throw ADBError.identity }
        let blob = try Self.androidPublicKey(external as Data)
        return Data((blob.base64EncodedString() + " jmgo@phone\0").utf8)
    }

    // AOSP libcrypto_utils/android_pubkey.cpp: fixed 2048-bit Android RSAPublicKey.
    static func androidPublicKey(_ der: Data) throws -> Data {
        guard der.count == 270, der.starts(with: [0x30,0x82,1,10,2,0x82,1,1,0]),
              der.suffix(5) == Data([2,3,1,0,1]) else { throw ADBError.identity }
        let modulus = Data(der.dropFirst(9).prefix(256).reversed())
        let n = (0..<64).map { modulus.word($0 * 4) }
        var inverse: UInt32 = 1
        for _ in 0..<5 { inverse = inverse &* (2 &- n[0] &* inverse) }
        // The legacy wire format includes R² mod n, R = 2^2048.
        var rr = [UInt32](repeating: 0, count: 64)
        rr[0] = 1
        for _ in 0..<4096 {
            var carry: UInt32 = 0
            for i in rr.indices {
                let high = rr[i] >> 31
                rr[i] = (rr[i] << 1) | carry; carry = high
            }
            if carry != 0 || !rr.reversed().lexicographicallyPrecedes(n.reversed()) {
                var borrow: UInt64 = 0
                for i in rr.indices {
                    let diff = UInt64(rr[i]) &- UInt64(n[i]) &- borrow
                    rr[i] = UInt32(truncatingIfNeeded: diff); borrow = diff >> 63
                }
            }
        }
        return Data(words: [64, 0 &- inverse] + n + rr + [65537])
    }
}
