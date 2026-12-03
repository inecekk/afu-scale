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

/// 用户档案：存 UserDefaults，用于下发给秤的触发命令和计算 BMI。
struct UserProfile: Equatable {
    var sex: Sex = .male
    var age: Int = 30
    var heightCm: Int = 170

    private enum Keys {
        static let sex = "profile.sex"
        static let age = "profile.age"
        static let heightCm = "profile.heightCm"
    }

    static func load(from defaults: UserDefaults = .standard) -> UserProfile {
        var profile = UserProfile()
        if let rawSex = defaults.object(forKey: Keys.sex) as? Int,
           let sex = Sex(rawValue: rawSex) {
            profile.sex = sex
        }
        if let age = defaults.object(forKey: Keys.age) as? Int {
            profile.age = age
        }
        if let height = defaults.object(forKey: Keys.heightCm) as? Int {
            profile.heightCm = height
        }
        return profile
    }

    func save(to defaults: UserDefaults = .standard) {
        defaults.set(sex.rawValue, forKey: Keys.sex)
        defaults.set(age, forKey: Keys.age)
        defaults.set(heightCm, forKey: Keys.heightCm)
    }

    /// BMI = 体重(kg) / 身高(m)^2，身高无效时返回 nil。
    func bmi(forWeightKg weightKg: Double) -> Double? {
        guard heightCm > 0 else { return nil }
        let heightM = Double(heightCm) / 100.0
        return weightKg / (heightM * heightM)
    }
}

/// 一条已锁定（type == 0x02）的测量记录。
struct WeightRecord: Identifiable, Codable, Equatable {
    var id: UUID
    var date: Date
    var weightKg: Double
    /// 原始阻抗候选值（Ω），仅为蓝牙包里的原始数值，不是体脂率等推算指标。
    var impedance1: Int?
    var impedance2: Int?
    /// 测量时的身高，用于日后回看 BMI（档案改了也不影响历史记录）。
    var heightCm: Int
    /// 身体成分估算（体脂率/水分/肌肉等）。v3 新增，老记录没有此字段时为 nil，
    /// Codable 对可选字段缺失自动解为 nil，不影响旧数据读取。
    var composition: BodyComposition?

    init(id: UUID = UUID(),
         date: Date = Date(),
         weightKg: Double,
         impedance1: Int? = nil,
         impedance2: Int? = nil,
         heightCm: Int,
         composition: BodyComposition? = nil) {
        self.id = id
        self.date = date
        self.weightKg = weightKg
        self.impedance1 = impedance1
        self.impedance2 = impedance2
        self.heightCm = heightCm
        self.composition = composition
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
