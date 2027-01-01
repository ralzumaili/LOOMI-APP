//
//  AppLanguage.swift
//  LOOMI-APP
//
//  Created by Renad Sameer Alharbi on 24/07/1448 AH.
//
import SwiftUI

enum AppLanguage: String, CaseIterable {
    case ar, en
    static let key = "appLanguage"

    // إذا ما اختار شي نمشي على لغة الجهاز
    static var current: AppLanguage {
        if let saved = UserDefaults.standard.string(forKey: key),
           let language = AppLanguage(rawValue: saved) { return language }
        return Bundle.main.preferredLocalizations.first?.hasPrefix("ar") == true ? .ar : .en
    }
    var locale: Locale { Locale(identifier: self == .ar ? "ar_SA" : "en_US") }
    var direction: LayoutDirection { self == .ar ? .rightToLeft : .leftToRight }
    var bundle: Bundle {
        Bundle.main.path(forResource: rawValue, ofType: "lproj").flatMap { Bundle(path: $0) } ?? .main
    }
}
