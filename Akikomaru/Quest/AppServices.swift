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
    let samples = SampleData.self
    let questionBoard: QuestionBoardService
    private let device: QuestController?
    private var subscriptions: Set<AnyCancellable> = []

    init(backend: Backend, directory: URL) {
        let store = StoreResultSink(directory: directory)
        ranking = store.ranking
        history = store.history
        demo = store.demo
        featureFlags = store.flags
        questionBoard = QuestionBoardService(directory: directory, loadPlayer: store.players.player)
        switch backend {
        case .mock:
            let mock = MockQuestController()
            quest = mock
            device = nil
            mock.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }
                .store(in: &subscriptions)
        case .device:
            let controller = QuestController(store: store)
            quest = controller
            device = controller
            controller.service.questionBoard = questionBoard
            questionBoard.sync.transport = controller.service
            controller.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }
                .store(in: &subscriptions)
            controller.service.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }
                .store(in: &subscriptions)
        }
        questionBoard.onChange = { [weak self] in self?.objectWillChange.send() }
    }

    convenience init(backend: Backend) throws {
        let root = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                               appropriateFor: nil, create: false)
        self.init(backend: backend, directory: root.appendingPathComponent("Akikomaru", isDirectory: true))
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
