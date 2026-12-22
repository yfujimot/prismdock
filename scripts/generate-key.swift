#!/usr/bin/env swift
import CryptoKit
import Foundation

// Usage: swift scripts/generate-key.swift [SOLO|PRO|TEAM] [OPTIONAL_SEED]
let tier = (CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "PRO").uppercased()
let chars = Array("ABCDEFGHJKLMNPQRSTUVWXYZ23456789")
let payload: String = {
    if CommandLine.arguments.count > 2 {
        return CommandLine.arguments[2].uppercased()
    }
    return String((0..<8).map { _ in chars.randomElement()! })
}()

let digest = SHA256.hash(data: Data("YFAPPS-PRISMDOCK-V1:\(tier):\(payload)".utf8))
let check = digest.compactMap { String(format: "%02X", $0) }.joined().prefix(4)
print("PRISM-\(tier)-\(payload)-\(check)")
