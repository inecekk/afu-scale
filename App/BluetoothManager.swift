import CoreBluetooth
import Foundation

/// 与沃莱 A1 体脂秤的 BLE 连接管理。
///
/// 秤平时不广播，轻踩/上秤才会唤醒并广播，所以扫描可以一直开着，
/// 由界面提示用户先踩一下秤。
@MainActor
final class BluetoothManager: NSObject, ObservableObject {
    enum ConnectionState: Equatable {
        case bluetoothOff
        case idle
        case scanning
        case connecting
        case connected
        case measuring

        var label: String {
            switch self {
            case .bluetoothOff: return "蓝牙未开启"
            case .idle: return "未连接"
            case .scanning: return "正在寻找秤…请轻踩一下秤把它唤醒"
            case .connecting: return "正在连接…"
            case .connected: return "已连接"
            case .measuring: return "已连接，请站上秤保持不动"
            }
        }
    }

    @Published private(set) var state: ConnectionState = .idle
    @Published private(set) var liveWeightKg: Double?
    @Published private(set) var liveImpedance1: Int?
    @Published private(set) var liveImpedance2: Int?
    /// 供体成分估算使用的主阻抗（Ω），随最近一个包更新。
    @Published private(set) var liveImpedanceOhms: Int?
    @Published private(set) var isLocked = false
    @Published var lastErrorMessage: String?

    /// 收到锁定结果（type == 0x02）时回调，由 App 层负责存记录。
    /// 同一次上秤秤可能重复发锁定包，App 层按时间间隔去重（见 ContentView）。
    var onLockedMeasurement: ((ScaleMeasurement) -> Void)?

    var profile: UserProfile

    private var central: CBCentralManager?
    private var scalePeripheral: CBPeripheral?
    private var writeCharacteristic: CBCharacteristic?
    private var didWriteParameters = false

    static let serviceUUID = CBUUID(string: "0000ffb0-0000-1000-8000-00805f9b34fb")
    static let writeUUID = CBUUID(string: "0000ffb1-0000-1000-8000-00805f9b34fb")
    static let notifyUUID = CBUUID(string: "0000ffb2-0000-1000-8000-00805f9b34fb")

    init(profile: UserProfile) {
        self.profile = profile
        super.init()
    }

    func startScanning() {
        if central == nil {
            central = CBCentralManager(delegate: self, queue: .main)
            // CBCentralManager 初始化后会回调 centralManagerDidUpdateState，
            // 在那里再真正开始扫描。
            state = .scanning
            return
        }
        beginScanIfPoweredOn()
    }

    func stopScanning() {
        central?.stopScan()
        if state == .scanning { state = .idle }
    }

    func disconnect() {
        if let peripheral = scalePeripheral {
            central?.cancelPeripheralConnection(peripheral)
        }
        resetConnection()
        state = .idle
    }

    private func beginScanIfPoweredOn() {
        guard let central, central.state == .poweredOn else {
            if central?.state == .poweredOff { state = .bluetoothOff }
            return
        }
        // 不按 service 过滤扫描：部分固件广播里不带 FFB0，
        // 改为在 didDiscover 里按名字 / 广播 service 判断（见下方）。
        central.scanForPeripherals(withServices: nil,
                                   options: [CBCentralManagerScanOptionAllowDuplicatesKey: false])
        state = .scanning
    }

    private func resetConnection() {
        scalePeripheral = nil
        writeCharacteristic = nil
        didWriteParameters = false
        liveWeightKg = nil
        liveImpedance1 = nil
        liveImpedance2 = nil
        liveImpedanceOhms = nil
        isLocked = false
    }

    private func writeUserParametersIfReady() {
        guard !didWriteParameters,
              let peripheral = scalePeripheral,
              let characteristic = writeCharacteristic else { return }
        let command = ScalePacketParser.userParametersCommand(profile: profile)
        peripheral.writeValue(command, for: characteristic, type: .withoutResponse)
        didWriteParameters = true
        state = .measuring
    }
}

// MARK: - CBCentralManagerDelegate

extension BluetoothManager: CBCentralManagerDelegate {
    nonisolated func centralManagerDidUpdateState(_ central: CBCentralManager) {
        Task { @MainActor in
            switch central.state {
            case .poweredOn:
                if self.scalePeripheral == nil { self.beginScanIfPoweredOn() }
            case .poweredOff:
                self.state = .bluetoothOff
            case .unauthorized:
                self.lastErrorMessage = "蓝牙权限未授权，请在系统设置里允许「体衡」使用蓝牙。"
                self.state = .idle
            default:
                break
            }
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager,
                                    didDiscover peripheral: CBPeripheral,
                                    advertisementData: [String: Any],
                                    rssi RSSI: NSNumber) {
        let name = peripheral.name
            ?? advertisementData[CBAdvertisementDataLocalNameKey] as? String
            ?? ""
        let advertisedServices = advertisementData[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID] ?? []
        let matchesName = name.contains("AFU-WL")
        let matchesService = advertisedServices.contains(BluetoothManager.serviceUUID)
        guard matchesName || matchesService else { return }

        Task { @MainActor in
            guard self.scalePeripheral == nil else { return }
            self.scalePeripheral = peripheral
            self.state = .connecting
            central.stopScan()
            central.connect(peripheral, options: nil)
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager,
                                    didConnect peripheral: CBPeripheral) {
        Task { @MainActor in
            self.state = .connected
            peripheral.delegate = self
            peripheral.discoverServices([BluetoothManager.serviceUUID])
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager,
                                    didFailToConnect peripheral: CBPeripheral,
                                    error: Error?) {
        Task { @MainActor in
            self.lastErrorMessage = "连接失败：\(error?.localizedDescription ?? "未知错误")"
            self.resetConnection()
            self.beginScanIfPoweredOn()
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager,
                                    didDisconnectPeripheral peripheral: CBPeripheral,
                                    error: Error?) {
        Task { @MainActor in
            self.resetConnection()
            // 秤测完会自动断开/休眠，回到扫描状态等下一次上秤。
            self.state = .idle
        }
    }
}

// MARK: - CBPeripheralDelegate

extension BluetoothManager: CBPeripheralDelegate {
    nonisolated func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        Task { @MainActor in
            if let error {
                self.lastErrorMessage = "发现服务失败：\(error.localizedDescription)"
                return
            }
            guard let service = peripheral.services?.first(where: { $0.uuid == BluetoothManager.serviceUUID }) else {
                self.lastErrorMessage = "没有找到秤的 FFB0 服务，这台设备可能不是沃莱 A1。"
                return
            }
            peripheral.discoverCharacteristics([BluetoothManager.writeUUID, BluetoothManager.notifyUUID],
                                               for: service)
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral,
                                didDiscoverCharacteristicsFor service: CBService,
                                error: Error?) {
        Task { @MainActor in
            if let error {
                self.lastErrorMessage = "发现特征失败：\(error.localizedDescription)"
                return
            }
            for characteristic in service.characteristics ?? [] {
                if characteristic.uuid == BluetoothManager.writeUUID {
                    self.writeCharacteristic = characteristic
                } else if characteristic.uuid == BluetoothManager.notifyUUID {
                    peripheral.setNotifyValue(true, for: characteristic)
                }
            }
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral,
                                didUpdateNotificationStateFor characteristic: CBCharacteristic,
                                error: Error?) {
        Task { @MainActor in
            if let error {
                self.lastErrorMessage = "开启通知失败：\(error.localizedDescription)"
                return
            }
            if characteristic.uuid == BluetoothManager.notifyUUID, characteristic.isNotifying {
                // 通知开好后才下发用户参数，触发秤进入测量流程。
                self.writeUserParametersIfReady()
            }
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral,
                                didUpdateValueFor characteristic: CBCharacteristic,
                                error: Error?) {
        guard characteristic.uuid == BluetoothManager.notifyUUID,
              let value = characteristic.value,
              let measurement = ScalePacketParser.parse(value) else { return }
        Task { @MainActor in
            // 协议 B 的纯阻抗包没有体重：只更新阻抗，不动体重/锁定状态。
            if measurement.kind == .impedanceOnly {
                self.liveImpedance1 = measurement.impedance1
                self.liveImpedanceOhms = measurement.impedanceOhms
                return
            }
            self.liveWeightKg = measurement.weightKg
            self.liveImpedance1 = measurement.impedance1
            self.liveImpedance2 = measurement.impedance2
            if let ohms = measurement.impedanceOhms {
                self.liveImpedanceOhms = ohms
            }
            self.isLocked = measurement.isLocked
            if measurement.isLocked {
                self.onLockedMeasurement?(measurement)
            }
        }
    }
}
