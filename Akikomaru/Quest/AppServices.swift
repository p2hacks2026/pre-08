import Combine
import Foundation

@MainActor
final class AppServices: ObservableObject {
    enum Backend { case mock, device }

    let objectWillChange = ObservableObjectPublisher()
    let quest: any QuestControlling
    let ranking: RankingStore
    let history: HistoryStore
    let demo: DemoStore
    let featureFlags: FeatureFlagsStore
    private let players: PlayerStore

    var profileFields: ProfileFields { (try? loadProfile()) ?? ProfileFields() }

    func loadProfile() throws -> ProfileFields {
        if let player = try players.player() { return player.profileFields }
        return ProfileFields(sharedProfile: SampleData.profile(for: displayNickname))
    }

    func saveProfile(_ fields: ProfileFields) throws -> ProfileFields {
        if device == nil {
            _ = try fields.validated()
            try players.loadOrCreate(nickname: displayNickname)
        }
        let saved = try players.updateProfile(fields)
        device?.service.publishNickname()
        objectWillChange.send()
        return saved
    }
    private let device: QuestController?
    private var subscriptions: Set<AnyCancellable> = []

    init(backend: Backend, directory: URL) {
        let store = StoreResultSink(directory: directory)
        players = store.players
        ranking = store.ranking
        history = store.history
        demo = store.demo
        featureFlags = store.flags
        switch backend {
        case .mock:
            let nickname = (try? store.players.player())?.nickname ?? ""
            let mock = MockQuestController(nickname: nickname)
            quest = mock
            device = nil
            mock.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }
                .store(in: &subscriptions)
        case .device:
            let controller = QuestController(store: store)
            quest = controller
            device = controller
            controller.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }
                .store(in: &subscriptions)
            controller.service.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }
                .store(in: &subscriptions)
        }
    }

    convenience init(backend: Backend) throws {
        let root = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                               appropriateFor: nil, create: false)
        let directoryName = backend == .mock ? "AkikomaruMock" : "Akikomaru"
        self.init(backend: backend, directory: root.appendingPathComponent(directoryName, isDirectory: true))
    }

    // 実機試験画面（DebugQuestView）が試験用の操作に使う。
    var deviceController: QuestController? { device }
    var lastRankingSync: Date? { device?.service.lastLedgerSync }
    var syncedDeviceCount: Int { device?.service.syncedPeers.count ?? 0 }
    var storageError: String? { device?.storageError }

    func rankingDidOpen() { device?.service.refreshRanking() }
    func open() { device?.open() }
    func close() { device?.close() }
    func appDidEnterBackground() { device?.appDidEnterBackground() }
    func appWillEnterForeground() { device?.appWillEnterForeground() }
}
