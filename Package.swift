// swift-tools-version: 6.0

import PackageDescription

// Kit targets compile in Swift 6 language mode and stay importable from Swift 5 apps.
// The Swift 5 test target is the check that the public API does not require Swift 6.
// firebase-ios-sdk 13.1.1 declares tools 6.2. This manifest stays on 6.0; resolving
// that dependency needs a SwiftPM that understands tools 6.2 (Xcode 26 on CI).
let package = Package(
    name: "KraigKit",
    defaultLocalization: "en",
    platforms: [
        .iOS(.v17),
        .macOS(.v14),
    ],
    products: [
        .library(name: "KraigLogging", targets: ["KraigLogging"]),
        .library(name: "KraigCrashlytics", targets: ["KraigCrashlytics"]),
        .library(name: "KraigStoreKit", targets: ["KraigStoreKit"]),
        .library(name: "KraigFirebase", targets: ["KraigFirebase"]),
        .library(name: "KraigShare", targets: ["KraigShare"]),
        .library(name: "KraigRating", targets: ["KraigRating"]),
        .library(name: "KraigWhatsNew", targets: ["KraigWhatsNew"]),
        .library(name: "KraigFeedback", targets: ["KraigFeedback"]),
        .library(name: "KraigMoreApps", targets: ["KraigMoreApps"]),
    ],
    dependencies: [
        .package(url: "https://github.com/firebase/firebase-ios-sdk", from: "13.1.1"),
    ],
    targets: [
        .target(
            name: "KraigLogging",
            swiftSettings: [
                .swiftLanguageMode(.v6),
            ]
        ),
        .target(
            name: "KraigCrashlytics",
            dependencies: [
                "KraigLogging",
                .product(name: "FirebaseCrashlytics", package: "firebase-ios-sdk"),
            ],
            swiftSettings: [
                .swiftLanguageMode(.v6),
            ]
        ),
        .target(
            name: "KraigStoreKit",
            dependencies: [
                "KraigLogging",
            ],
            swiftSettings: [
                .swiftLanguageMode(.v6),
            ]
        ),
        .target(
            name: "KraigFirebase",
            dependencies: [
                "KraigLogging",
                .product(name: "FirebaseCore", package: "firebase-ios-sdk"),
                .product(name: "FirebaseAppCheck", package: "firebase-ios-sdk"),
            ],
            swiftSettings: [
                .swiftLanguageMode(.v6),
            ]
        ),
        .target(
            name: "KraigShare",
            dependencies: [
                "KraigLogging",
            ],
            swiftSettings: [
                .swiftLanguageMode(.v6),
            ]
        ),
        .target(
            name: "KraigRating",
            dependencies: [
                "KraigLogging",
            ],
            resources: [
                .copy("PrivacyInfo.xcprivacy"),
            ],
            swiftSettings: [
                .swiftLanguageMode(.v6),
            ]
        ),
        .target(
            name: "KraigWhatsNew",
            resources: [
                .copy("PrivacyInfo.xcprivacy"),
            ],
            swiftSettings: [
                .swiftLanguageMode(.v6),
            ]
        ),
        .target(
            name: "KraigFeedback",
            dependencies: [
                "KraigLogging",
                .product(name: "FirebaseCore", package: "firebase-ios-sdk"),
                .product(name: "FirebaseAppCheck", package: "firebase-ios-sdk"),
                .product(name: "FirebaseFunctions", package: "firebase-ios-sdk"),
            ],
            resources: [
                .process("Resources"),
                .copy("PrivacyInfo.xcprivacy"),
            ],
            swiftSettings: [
                .swiftLanguageMode(.v6),
            ]
        ),
        .target(
            name: "KraigMoreApps",
            dependencies: [
                "KraigShare",
            ],
            resources: [
                .process("Resources"),
            ],
            swiftSettings: [
                .swiftLanguageMode(.v6),
            ]
        ),
        .testTarget(
            name: "KraigLoggingTests",
            dependencies: ["KraigLogging"],
            swiftSettings: [
                .swiftLanguageMode(.v6),
            ]
        ),
        .testTarget(
            name: "KraigCrashlyticsTests",
            dependencies: [
                "KraigCrashlytics",
                "KraigLogging",
            ],
            swiftSettings: [
                .swiftLanguageMode(.v6),
            ]
        ),
        .testTarget(
            name: "KraigMoreAppsTests",
            dependencies: [
                "KraigMoreApps",
                "KraigShare",
            ],
            resources: [
                .copy("Resources/lookup.json"),
            ],
            swiftSettings: [
                .swiftLanguageMode(.v6),
            ]
        ),
        .testTarget(
            name: "KraigFeedbackTests",
            dependencies: [
                "KraigFeedback",
                "KraigLogging",
                .product(name: "FirebaseFunctions", package: "firebase-ios-sdk"),
            ],
            swiftSettings: [
                .swiftLanguageMode(.v6),
            ]
        ),
        .testTarget(
            name: "KraigWhatsNewTests",
            dependencies: ["KraigWhatsNew"],
            swiftSettings: [
                .swiftLanguageMode(.v6),
            ]
        ),
        .testTarget(
            name: "KraigRatingTests",
            dependencies: [
                "KraigRating",
                "KraigLogging",
            ],
            swiftSettings: [
                .swiftLanguageMode(.v6),
            ]
        ),
        .testTarget(
            name: "KraigShareTests",
            dependencies: [
                "KraigShare",
                "KraigLogging",
            ],
            swiftSettings: [
                .swiftLanguageMode(.v6),
            ]
        ),
        .testTarget(
            name: "KraigFirebaseTests",
            dependencies: [
                "KraigFirebase",
                "KraigLogging",
            ],
            swiftSettings: [
                .swiftLanguageMode(.v6),
            ]
        ),
        .testTarget(
            name: "KraigStoreKitTests",
            dependencies: [
                "KraigStoreKit",
                "KraigLogging",
            ],
            resources: [
                .copy("Resources/KraigKitTest.storekit"),
            ],
            swiftSettings: [
                .swiftLanguageMode(.v6),
            ]
        ),
        .testTarget(
            name: "KraigKitSwift5ClientTests",
            dependencies: [
                "KraigLogging",
                "KraigCrashlytics",
                "KraigStoreKit",
                "KraigFirebase",
                "KraigShare",
                "KraigRating",
                "KraigWhatsNew",
                "KraigFeedback",
                "KraigMoreApps",
            ],
            swiftSettings: [
                .swiftLanguageMode(.v5),
            ]
        ),
    ]
)
