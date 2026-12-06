// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "SuperPrompter",
    platforms: [.macOS(.v13)],
    products: [
        .executable(name: "SuperPrompter", targets: ["SuperPrompter"])
    ],
    targets: [
        .target(
            name: "SuperPrompterCore"
        ),
        .executableTarget(
            name: "SuperPrompter",
            dependencies: ["SuperPrompterCore"]
        ),
        .executableTarget(
            name: "SuperPrompterSelfTest",
            dependencies: ["SuperPrompterCore"],
            path: "Tests/SuperPrompterSelfTest"
        )
    ]
)
