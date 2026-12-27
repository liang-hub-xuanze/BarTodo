// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "BarTodo",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "BarTodo"),
        .testTarget(name: "BarTodoTests", dependencies: ["BarTodo"]),
    ]
)
