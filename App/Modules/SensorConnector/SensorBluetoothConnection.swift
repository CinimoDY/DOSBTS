//
//  SensorBLEConnection.swift
//  DOSBTS
//

import Combine
import CoreBluetooth
import Foundation

// MARK: - SensorPeripheralType

enum SensorPeripheralType {
    case unknown
    case foundPeripheral
    case knownPeripheral
    case connectedPeripheral
}

// MARK: - SensorBluetoothConnection

class SensorBluetoothConnection: NSObject, SensorConnectionProtocol, CBCentralManagerDelegate, CBPeripheralDelegate {
    // MARK: Lifecycle

    init(subject: PassthroughSubject<DirectAction, DirectError>, serviceUUID: CBUUID) {
        DirectLog.info("init")

        super.init()

        self.subject = subject
        self.serviceUUID = serviceUUID
        managerQueue.setSpecific(key: managerQueueKey, value: true)
        // The restore identifier lets iOS relaunch the app for the next reading
        // after it was removed from memory (TN3115). One per connection type, so
        // a switch of connection never picks up the other type's peripheral.
        self.manager = CBCentralManager(delegate: self, queue: managerQueue, options: [
            CBCentralManagerOptionShowPowerAlertKey: true,
            CBCentralManagerOptionRestoreIdentifierKey: "libre-direct.sensor-ble-connection.\(type(of: self))",
        ])
    }

    deinit {
        DirectLog.info("deinit")

        // The last reference can go away on the queue itself, where a sync would trap.
        if DispatchQueue.getSpecific(key: managerQueueKey) == true {
            disconnect()
        } else {
            managerQueue.sync {
                disconnect()
            }
        }
    }

    // MARK: Internal

    var serviceUUID: CBUUID?
    var manager: CBCentralManager?

    let managerQueue = DispatchQueue(label: "libre-direct.sensor-ble-connection.queue")
    private let managerQueueKey = DispatchSpecificKey<Bool>()
    weak var subject: PassthroughSubject<DirectAction, DirectError>?

    var stayConnected = false
    var sensor: Sensor?
    var sensorInterval = 1
    var peripheralType: SensorPeripheralType = .unknown

    /// Peripherals iOS kept for us while the app was gone; used once by `takeRestoredPeripheral`.
    var restoredPeripherals: [CBPeripheral] = []

    /// True while a restored link still delivers readings, so it needs no second unlock.
    /// A link that iOS only just connected, or one that dropped since, does need it.
    var isRestoredLinkStreaming = false

    var peripheralName: String {
        preconditionFailure("This property must be overridden")
    }

    var peripheral: CBPeripheral? {
        didSet {
            oldValue?.delegate = nil
            peripheral?.delegate = self

            if let peripheralUUID = peripheral?.identifier.uuidString {
                sendUpdate(peripheralUUID: peripheralUUID)
            }
        }
    }

    func getConfiguration(sensor: Sensor) -> [SensorConnectionConfigurationOption] {
        return []
    }

    func pairConnection() {
        DirectLog.info("PairSensor")

        sendUpdate(connectionState: .pairing)

        managerQueue.async {
            self.find()
        }
    }

    func connectConnection(sensor: Sensor, sensorInterval: Int) {
        DirectLog.info("ConnectSensor: \(sensor)")

        self.sensor = sensor
        self.sensorInterval = sensorInterval

        setStayConnected(stayConnected: true)

        managerQueue.async {
            self.find()
        }
    }

    func disconnectConnection() {
        DirectLog.info("DisconnectConnection")

        setStayConnected(stayConnected: false)

        managerQueue.async {
            self.disconnect()
        }
    }

    func find() {
        guard let manager else {
            DirectLog.error("Guard: manager is nil")
            return
        }

        guard let serviceUUID else {
            DirectLog.error("Guard: serviceUUID is nil")
            return
        }

        guard manager.state == .poweredOn else {
            DirectLog.error("Guard: manager.state \(manager.state.rawValue) is not .poweredOn")
            return
        }

        guard !connectRestoredPeripheral(from: manager, as: .knownPeripheral) else {
            return
        }

        if let peripheralUUIDString = UserDefaults.standard.connectionPeripheralUUID,
           let peripheralUUID = UUID(uuidString: peripheralUUIDString),
           let retrievedPeripheral = manager.retrievePeripherals(withIdentifiers: [peripheralUUID]).first,
           checkRetrievedPeripheral(peripheral: retrievedPeripheral)
        {
            DirectLog.info("Connect from retrievePeripherals")

            if let connectedPeripheral = manager.retrieveConnectedPeripherals(withServices: [serviceUUID]).first,
               connectedPeripheral.identifier == retrievedPeripheral.identifier
            {
                peripheralType = .connectedPeripheral
            } else {
                peripheralType = .knownPeripheral
            }

            connect(retrievedPeripheral)

        } else {
            DirectLog.info("Scan for peripherals")

            peripheralType = .foundPeripheral
            scan()
        }
    }

    /// Returns true when a restored link is in use and there is nothing left to find.
    func connectRestoredPeripheral(from manager: CBCentralManager, as type: SensorPeripheralType) -> Bool {
        guard !isRestoredLinkStreaming else {
            return true
        }

        guard let restoredPeripheral = takeRestoredPeripheral(from: manager) else {
            return false
        }

        peripheralType = type

        guard restoredPeripheral.state == .connected, restoredPeripheral.isNotifying, let serviceUUID else {
            DirectLog.info("Connect from restored state")
            connect(restoredPeripheral)
            return true
        }

        // Already connected: go on without `connect`, which may not report back,
        // and without `resetBuffer`, which could drop the reading that woke the app.
        DirectLog.info("Continue restored connection")
        isRestoredLinkStreaming = true
        peripheral = restoredPeripheral
        sendUpdate(connectionState: .connected)
        restoredPeripheral.discoverServices([serviceUUID])
        return true
    }

    /// The restored peripheral of the current sensor. Any other one is released,
    /// so iOS stops waking the app for a sensor that is no longer in use.
    private func takeRestoredPeripheral(from manager: CBCentralManager) -> CBPeripheral? {
        let match = restoredPeripherals.first { $0.identifier.uuidString == UserDefaults.standard.connectionPeripheralUUID }

        restoredPeripherals
            .filter { $0.identifier != match?.identifier }
            .forEach { manager.cancelPeripheralConnection($0) }
        restoredPeripherals = []

        return match
    }

    func scan() {
        guard let manager else {
            DirectLog.error("Guard: manager is nil")
            return
        }

        guard let serviceUUID else {
            DirectLog.error("Guard: serviceUUID is nil")
            return
        }

        sendUpdate(connectionState: .scanning)
        manager.scanForPeripherals(withServices: [serviceUUID], options: nil)
    }

    func disconnect() {
        guard let manager else {
            DirectLog.error("Guard: manager is nil")
            return
        }

        isRestoredLinkStreaming = false

        if manager.isScanning {
            manager.stopScan()
        }

        if let peripheral = peripheral {
            manager.cancelPeripheralConnection(peripheral)
            self.peripheral = nil
        }

        sendUpdate(connectionState: .disconnected)
        sensor = nil
    }

    func connect(_ peripheral: CBPeripheral) {
        guard let manager else {
            DirectLog.error("Guard: manager is nil")
            return
        }

        self.peripheral = peripheral

        manager.connect(peripheral, options: nil)
        sendUpdate(connectionState: .connecting)
    }

    func resetBuffer() {
        preconditionFailure("This method must be overridden")
    }

    func setStayConnected(stayConnected: Bool) {
        self.stayConnected = stayConnected
    }

    func checkRetrievedPeripheral(peripheral: CBPeripheral) -> Bool {
        preconditionFailure("This property must be overridden")
    }

    func centralManager(_ central: CBCentralManager, willRestoreState dict: [String: Any]) {
        restoredPeripherals = dict[CBCentralManagerRestoredStatePeripheralsKey] as? [CBPeripheral] ?? []

        DirectLog.info("Restore state, peripherals: \(restoredPeripherals.count)")
    }

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        guard let manager else {
            DirectLog.error("Guard: manager is nil")
            return
        }

        if manager.state != .poweredOn {
            // The link is gone, and iOS may not report a disconnect for it.
            isRestoredLinkStreaming = false
        }

        switch manager.state {
        case .poweredOff:
            sendUpdate(connectionState: .powerOff)

        case .poweredOn:
            sendUpdate(connectionState: .disconnected)

            guard stayConnected else {
                break
            }

            find()
        default:
            sendUpdate(connectionState: .unknown)
        }
    }

    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral, advertisementData: [String: Any], rssi RSSI: NSNumber) {
        guard let manager else {
            DirectLog.error("Guard: manager is nil")
            return
        }

        guard peripheral.name?.lowercased().starts(with: peripheralName) ?? false else {
            return
        }

        manager.stopScan()
        connect(peripheral)
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        isRestoredLinkStreaming = false
        sendUpdate(connectionState: .disconnected)
        sendUpdate(error: error)

        guard stayConnected else {
            return
        }

        connect(peripheral)
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        isRestoredLinkStreaming = false
        sendUpdate(connectionState: .disconnected)
        sendUpdate(error: error)

        guard stayConnected else {
            return
        }

        connect(peripheral)
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        resetBuffer()

        guard let serviceUUID else {
            DirectLog.error("Guard: serviceUUID is nil")
            return
        }

        sendUpdate(connectionState: .connected)
        peripheral.discoverServices([serviceUUID])
    }
}

// MARK: - CBPeripheral + isNotifying

private extension CBPeripheral {
    var isNotifying: Bool {
        services?.contains { $0.characteristics?.contains { $0.isNotifying } ?? false } ?? false
    }
}
