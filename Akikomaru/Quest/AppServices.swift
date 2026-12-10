import Combine
import Foundation

@MainActor
final class AppServices: ObservableObject {
    enum Backend { case mock, device }

    enum AttendanceStatus {
        case unchecked, checking, awarded(AttendanceRecord), alreadyAwarded(AttendanceRecord)
        case locationFailed(AttendanceLocator.Failure), storageFailed
    }

    private(set) var attendanceStatus: AttendanceStatus = .unchecked {
        willSet { objectWillChange.send() }
    }
    private(set) var demoAttendanceStatus: AttendanceStatus = .unchecked {
        willSet { objectWillChange.send() }
    }
    private(set) var attendanceStatusDate: Date?
    private let attendance: AttendanceStore
    private let locator = AttendanceLocator()
    private var attemptedAttendanceInForeground = false

    let objectWillChange = ObservableObjectPublisher()
    let quest: any QuestControlling
    let ranking: RankingStore
    let history: HistoryStore
    let hostRecruits: HostRecruitStore
    let demo: DemoStore
    let featureFlags: FeatureFlagsStore
    let questionBoard: QuestionBoardService
    let weather: WeatherLoader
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
    enum RenameError: Error { case busy }

    /// ニックネームを変える（ホームにいるときだけ）。
    func saveNickname(_ input: String) throws {
        let name = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { throw PlayerStore.NicknameError.empty }
        guard name.count <= Rules.maximumNicknameLength else { throw PlayerStore.NicknameError.tooLong }
        guard name != displayNickname else { return }
        if let device {
            guard device.rename(name) else { throw RenameError.busy }
        } else if let mock = quest as? MockQuestController {
            guard case .home = mock.state else { throw RenameError.busy }
            if try players.player() != nil { try players.updateNickname(name) }
            mock.setNickname(name)
        }
        objectWillChange.send()
    }

    /// 知恵袋に書き込む前に、この端末のプレイヤーを用意する（Mockでは初回起動で保存されないため）。
    func prepareBoardPlayer() throws {
        if device == nil, try players.player() == nil, !displayNickname.isEmpty {
            try players.loadOrCreate(nickname: displayNickname)
        }
    }
    private let device: QuestController?
    private var subscriptions: Set<AnyCancellable> = []

    init(backend: Backend, directory: URL) {
        let store = StoreResultSink(directory: directory)
        players = store.players
        ranking = store.ranking
        history = store.history
        demo = store.demo
        attendance = AttendanceStore(directory: directory)
        hostRecruits = HostRecruitStore(directory: directory)
        featureFlags = store.flags
        questionBoard = QuestionBoardService(directory: directory, loadPlayer: store.players.player)
        weather = WeatherLoader(directory: directory)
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
            controller.service.questionBoard = questionBoard
            questionBoard.sync.transport = controller.service
            controller.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }
                .store(in: &subscriptions)
            controller.service.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }
                .store(in: &subscriptions)
        }
        questionBoard.onChange = { [weak self] in self?.objectWillChange.send() }
        weather.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &subscriptions)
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
    func open() {
        device?.open()
        Task { await weather.refreshIfNeeded() }
    }
    func close() { device?.close() }
    func appDidEnterBackground() {
        device?.appDidEnterBackground()
        attemptedAttendanceInForeground = false
        cancelAttendanceCheck()
    }
    func appWillEnterForeground() {
        device?.appWillEnterForeground()
        Task { await weather.refreshIfNeeded() }
    }

    func checkAttendanceOnForeground() {
        guard device != nil, !displayNickname.isEmpty, !displayDemoMode,
              !attemptedAttendanceInForeground else { return }
        attemptedAttendanceInForeground = true
        checkAttendance(askPermission: false)
    }

    func checkAttendance(askPermission: Bool = true) {
        guard let device, !displayDemoMode, !locator.isChecking else { return }
        let now = Date()
        attendanceStatusDate = now
        do {
            if let record = try attendance.record(on: now) {
                attendanceStatus = .alreadyAwarded(record)
                return
            }
        } catch {
            attendanceStatus = .storageFailed
            return
        }
        attendanceStatus = .unchecked
        locator.check(askPermission: askPermission) { [weak self, weak device] result in
            guard let self, let device, !self.displayDemoMode else { return }
            let confirmedAt = Date()
            self.attendanceStatusDate = confirmedAt
            switch result {
            case .success:
                do {
                    switch try self.attendance.checkIn(at: confirmedAt) {
                    case .awarded(let record): self.attendanceStatus = .awarded(record)
                    case .alreadyAwarded(let record): self.attendanceStatus = .alreadyAwarded(record)
                    }
                    device.refreshAttendanceXP()
                } catch {
                    self.attendanceStatus = .storageFailed
                }
            case .failure(let failure): self.attendanceStatus = .locationFailed(failure)
            }
        }
        if locator.isChecking { attendanceStatus = .checking }
    }

    func simulateAttendance() {
        guard let device, displayDemoMode else { return }
        do {
            switch try demo.checkIn(on: Date()) {
            case .awarded(let record): demoAttendanceStatus = .awarded(record)
            case .alreadyAwarded(let record): demoAttendanceStatus = .alreadyAwarded(record)
            }
            device.refreshAttendanceXP()
        } catch {
            demoAttendanceStatus = .storageFailed
        }
    }

    func setDemoMode(_ enabled: Bool) {
        quest.setDemoMode(enabled)
        if displayDemoMode { cancelAttendanceCheck() }
    }

    func resetDemoData() {
        quest.applyDemoStart()
        demoAttendanceStatus = .unchecked
    }

    private func cancelAttendanceCheck() {
        locator.cancel()
        if case .checking = attendanceStatus { attendanceStatus = .unchecked }
    }
}
