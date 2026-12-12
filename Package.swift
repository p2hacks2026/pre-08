// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "AkikomaruCore",
    platforms: [.iOS(.v16)],
    products: [.library(name: "AkikomaruCore", targets: ["AkikomaruCore"])],
    targets: [
        .target(
            name: "AkikomaruCore", path: "Akikomaru",
            exclude: ["AkikomaruApp.swift", "ContentView.swift", "Contract", "Mock", "Debug",
                      "Quest/QuestController.swift", "Quest/AppServices.swift", "Quest/AttendanceLocator.swift",
                      "Quest/WeatherLoader.swift",
                      "Net/PeerLink.swift", "Net/Proximity.swift", "Net/CoordinatorService.swift",
                      "Net/ParticipantService.swift"],
            sources: ["Core", "Net/PeerMessage.swift", "Net/DeliveryBuilder.swift", "Quest/StoreResultSink.swift"]
        ),
        .testTarget(name: "AkikomaruCoreTests", dependencies: ["AkikomaruCore"])
    ]
)
