import Foundation

/// 性别：数值与秤的触发命令一致（1 = 女，2 = 男），见逆向文章的写入参数。
enum Sex: Int, Codable, CaseIterable, Identifiable {
    case female = 1
    case male = 2

    var id: Int { rawValue }

    var label: String {
        switch self {
        case .female: return "女"
        case .male: return "男"
        }
    }
}

/// 成员档案（v3.2 起支持多成员）：性别/年龄/身高用于下发给秤的触发命令、
/// 本地计算 BMI 和身体成分估算。
struct UserProfile: Equatable, Codable, Identifiable {
    var id: UUID = UUID()
    var name: String = "我"
    var sex: Sex = .male
    var age: Int = 30
    var heightCm: Int = 170

    // MARK: - v3.1 及更早的单人档案键（仅用于迁移到多成员存储）

    private enum LegacyKeys {
        static let sex = "profile.sex"
        static let age = "profile.age"
        static let heightCm = "profile.heightCm"
    }

    static func load(from defaults: UserDefaults = .standard) -> UserProfile {
        var profile = UserProfile()
        if let rawSex = defaults.object(forKey: LegacyKeys.sex) as? Int,
           let sex = Sex(rawValue: rawSex) {
            profile.sex = sex
        }
        if let age = defaults.object(forKey: LegacyKeys.age) as? Int {
            profile.age = age
        }
        if let height = defaults.object(forKey: LegacyKeys.heightCm) as? Int {
            profile.heightCm = height
        }
        return profile
    }

    /// BMI = 体重(kg) / 身高(m)^2，身高无效时返回 nil。
    func bmi(forWeightKg weightKg: Double) -> Double? {
        guard heightCm > 0 else { return nil }
        let heightM = Double(heightCm) / 100.0
        return weightKg / (heightM * heightM)
    }
}

/// 多成员档案存储：UserDefaults 存 JSON 数组 + 当前成员 id。
/// 首次启动时把旧的单人档案迁移为第一个成员（名字「我」）。
@MainActor
final class ProfileStore: ObservableObject {
    @Published private(set) var profiles: [UserProfile] = []
    @Published private(set) var currentId: UUID

    private enum Keys {
        static let profiles = "profiles.v1"
        static let currentId = "profiles.currentId"
    }

    init(defaults: UserDefaults = .standard) {
        if let data = defaults.data(forKey: Keys.profiles),
           let decoded = try? JSONDecoder().decode([UserProfile].self, from: data),
           !decoded.isEmpty {
            profiles = decoded
            if let saved = defaults.string(forKey: Keys.currentId),
               let uuid = UUID(uuidString: saved),
               decoded.contains(where: { $0.id == uuid }) {
                currentId = uuid
            } else {
                currentId = decoded[0].id
            }
        } else {
            let migrated = UserProfile.load(from: defaults)
            profiles = [migrated]
            currentId = migrated.id
            persist()
        }
    }

    var current: UserProfile {
        profiles.first { $0.id == currentId } ?? profiles[0]
    }

    /// 按 id 查成员；id 为 nil（v3.2 之前的老记录）时视为第一个成员。
    func profile(id: UUID?) -> UserProfile? {
        guard let id else { return profiles.first }
        return profiles.first { $0.id == id }
    }

    func setCurrent(_ id: UUID) {
        guard profiles.contains(where: { $0.id == id }) else { return }
        currentId = id
        persist()
    }

    /// 新增成员并自动切换为当前成员。
    func add(_ profile: UserProfile) {
        profiles.append(profile)
        currentId = profile.id
        persist()
    }

    func update(_ profile: UserProfile) {
        guard let index = profiles.firstIndex(where: { $0.id == profile.id }) else { return }
        profiles[index] = profile
        persist()
    }

    func delete(at offsets: IndexSet) {
        guard profiles.count > offsets.count else { return }
        let removedIds = offsets.map { profiles[$0].id }
        profiles.remove(atOffsets: offsets)
        if removedIds.contains(currentId) {
            currentId = profiles[0].id
        }
        persist()
    }

    private func persist(defaults: UserDefaults = .standard) {
        if let data = try? JSONEncoder().encode(profiles) {
            defaults.set(data, forKey: Keys.profiles)
        }
        defaults.set(currentId.uuidString, forKey: Keys.currentId)
    }
}

/// 一条测量记录（秤锁定包或手动录入）。
struct WeightRecord: Identifiable, Codable, Equatable {
    var id: UUID
    var date: Date
    var weightKg: Double
    /// 原始阻抗候选值（Ω），仅为蓝牙包里的原始数值，不是体脂率等推算指标。
    /// 手动录入的记录为 nil。
    var impedance1: Int?
    var impedance2: Int?
    /// 测量时的身高，用于日后回看 BMI（档案改了也不影响历史记录）。
    var heightCm: Int
    /// 身体成分估算（体脂率/水分/肌肉等）。v3 新增，老记录没有此字段时为 nil，
    /// Codable 对可选字段缺失自动解为 nil，不影响旧数据读取。
    var composition: BodyComposition?
    /// 归属成员（v3.2 新增）。老记录没有此字段时为 nil，视为第一个成员。
    var profileId: UUID?

    init(id: UUID = UUID(),
         date: Date = Date(),
         weightKg: Double,
         impedance1: Int? = nil,
         impedance2: Int? = nil,
         heightCm: Int,
         composition: BodyComposition? = nil,
         profileId: UUID? = nil) {
        self.id = id
        self.date = date
        self.weightKg = weightKg
        self.impedance1 = impedance1
        self.impedance2 = impedance2
        self.heightCm = heightCm
        self.composition = composition
        self.profileId = profileId
    }

    var bmi: Double? {
        guard heightCm > 0 else { return nil }
        let heightM = Double(heightCm) / 100.0
        return weightKg / (heightM * heightM)
    }
}

/// 本地记录存储：Documents/records.json，无任何网络与第三方依赖。
@MainActor
final class RecordStore: ObservableObject {
    @Published private(set) var records: [WeightRecord] = []

    private let fileURL: URL

    init(fileManager: FileManager = .default) {
        let documents = fileManager.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? fileManager.temporaryDirectory
        fileURL = documents.appendingPathComponent("records.json")
        load()
    }

    func add(_ record: WeightRecord) {
        records.append(record)
        records.sort { $0.date < $1.date }
        persist()
    }

    /// 按 id 替换一条记录（用于「改归属」等场景）。
    func update(_ record: WeightRecord) {
        guard let index = records.firstIndex(where: { $0.id == record.id }) else { return }
        records[index] = record
        persist()
    }

    // History 列表按时间倒序展示，删除时传回真实记录对象，避免偏移对不上。
    func delete(_ record: WeightRecord) {
        records.removeAll { $0.id == record.id }
        persist()
    }

    func removeAll() {
        records.removeAll()
        persist()
    }

    private func load() {
        guard let data = try? Data(contentsOf: fileURL),
              let decoded = try? JSONDecoder().decode([WeightRecord].self, from: data) else {
            records = []
            return
        }
        records = decoded.sorted { $0.date < $1.date }
    }

    private func persist() {
        guard let data = try? JSONEncoder().encode(records) else { return }
        try? data.write(to: fileURL, options: [.atomic])
    }
}
