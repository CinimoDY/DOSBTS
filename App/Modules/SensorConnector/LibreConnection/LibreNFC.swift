//
//  LibrePairing.swift
//  DOSBTS
//
//  Special thanks to: guidos
//

import Combine
import Foundation

#if canImport(CoreNFC)
import CoreNFC

class LibreNFC: NSObject, NFCTagReaderSessionDelegate {
    // MARK: Internal

    func readSensor(enableStreaming: Bool) async throws -> LibrePairingResult {
        self.enableStreaming = enableStreaming

        return try await withCheckedThrowingContinuation { continuation in
            session = nil
            activeContinuation.set(continuation, cancellingPreviousWith: LibrePairingError.canceled)

            if NFCTagReaderSession.readingAvailable {
                session = NFCTagReaderSession(pollingOption: .iso15693, delegate: self, queue: nfcQueue)
                session?.alertMessage = LocalizedString("Hold the top edge of your iPhone close to the sensor.")
                session?.begin()
            } else {
                returnWithError(LibrePairingError.nfcNotAvailable, in: nil)
            }
        }
    }

    func tagReaderSessionDidBecomeActive(_ session: NFCTagReaderSession) {}

    func tagReaderSession(_ session: NFCTagReaderSession, didInvalidateWithError error: Error) {
        // Always finish the scan: this is the only callback after a cancel or a timeout.
        // After a completed scan there is nothing left to finish, so this does nothing.
        // The late end of an earlier scan must not finish a new one.
        guard self.session === session else { return }

        activeContinuation.resume(with: .failure(LibrePairingError.forInvalidation(error)))
        self.session = nil
    }

    func tagReaderSession(_ session: NFCTagReaderSession, didDetect tags: [NFCTag]) {
        Task {
            guard let firstTag = tags.first else {
                returnWithError(LibrePairingError.noTagFound, in: session)
                return
            }

            guard case .iso15693(let tag) = firstTag else {
                returnWithError(LibrePairingError.noIsoTagFound, in: session)
                return
            }

            for retry in 0 ..< retryCount {
                do {
                    try await session.connect(to: firstTag)
                    break
                } catch {
                    if retry == retryCount - 1 {
                        returnWithError(LibrePairingError.failedToConnect, in: session)
                        return
                    } else {
                        continue
                    }
                }
            }

            let sensorUID = Data(tag.identifier.reversed())

            // let patchInfo = Data(hexString: "A500010001000000C04E1E0D0101040C04303955374E36584A50A7E9")!
            // let patchInfo = Data(hexString: "A5A5A5A5A5A5A5A500010001000000C04E1E0D0101040C043041504445324D4A446500")!

            var patchInfo = Data()
            for retry in 0 ..< retryCount {
                do {
                    patchInfo = try await tag.customCommand(requestFlags: .highDataRate, customCommandCode: 0xA1, customRequestParameters: Data())
                    break
                } catch {
                    if retry == retryCount - 1 {
                        returnWithError(LibrePairingError.invalidPatchInfo(patchInfo: patchInfo.hex), in: session)
                        return
                    } else {
                        continue
                    }
                }
            }

            guard patchInfo.count >= 6 else {
                returnWithError(LibrePairingError.invalidPatchInfo(patchInfo: patchInfo.hex), in: session)
                return
            }

            let type = SensorType(patchInfo)

            if type == .libre3 {
                guard patchInfo.count >= 28 else {
                    returnWithError(LibrePairingError.invalidPatchInfo(patchInfo: patchInfo.hex), in: session)
                    return
                }

                let sensor = Sensor.libre3Sensor(uuid: sensorUID, patchInfo: patchInfo)

                returnWithResult(isPaired: true, sensor: sensor, readings: [], in: session)
                return
            }

            let blocks = 43
            let requestBlocks = 3

            let requests = Int(ceil(Double(blocks) / Double(requestBlocks)))
            let remainder = blocks % requestBlocks
            var dataArray = [Data](repeating: Data(), count: blocks)

            for i in 0 ..< requests {
                let requestFlags: NFCISO15693RequestFlag = [.highDataRate, .address]
                let blockRange = NSRange(UInt8(i * requestBlocks) ... UInt8(i * requestBlocks + (i == requests - 1 ? (remainder == 0 ? requestBlocks : remainder) : requestBlocks) - (requestBlocks > 1 ? 1 : 0)))

                for retry in 0 ..< retryCount {
                    do {
                        let blockArray = try await tag.readMultipleBlocks(requestFlags: requestFlags, blockRange: blockRange)
                        for j in 0 ..< blockArray.count {
                            dataArray[i * requestBlocks + j] = blockArray[j]
                        }
                        break
                    } catch {
                        if retry == retryCount - 1 {
                            returnWithError(LibrePairingError.failedToRead, in: session)
                            return
                        } else {
                            continue
                        }
                    }
                }

                if i == requests - 1 {
                    var rxBuffer = Data()
                    for (_, data) in dataArray.enumerated() {
                        if !data.isEmpty {
                            rxBuffer.append(data)
                        }
                    }

                    guard rxBuffer.count >= 344 else {
                        returnWithError(LibrePairingError.invalidBuffer, in: session)
                        return
                    }

                    switch type {
                    case .libre1:
                        let sensor = Sensor.libreStyleSensor(uuid: sensorUID, patchInfo: patchInfo, fram: rxBuffer)

                        if let factoryCalibration = sensor.factoryCalibration {
                            let readings = LibreUtility.parseFRAM(calibration: factoryCalibration, pairingTimestamp: sensor.pairingTimestamp, fram: rxBuffer)

                            returnWithResult(isPaired: false, sensor: sensor, readings: readings.history + readings.trend, in: session)
                            return
                        }

                    case .libreUS14day:
                        guard let fram = Libre2EUtility.decryptFRAM(uuid: sensorUID, patchInfo: patchInfo, fram: rxBuffer) else {
                            break
                        }

                        let sensor = Sensor.libreStyleSensor(uuid: sensorUID, patchInfo: patchInfo, fram: fram)

                        if let factoryCalibration = sensor.factoryCalibration {
                            let readings = LibreUtility.parseFRAM(calibration: factoryCalibration, pairingTimestamp: sensor.pairingTimestamp, fram: fram)

                            returnWithResult(isPaired: false, sensor: sensor, readings: readings.history + readings.trend, in: session)
                            return
                        }

                    case .libre2EU:
                        guard let fram = Libre2EUtility.decryptFRAM(uuid: sensorUID, patchInfo: patchInfo, fram: rxBuffer) else {
                            break
                        }

                        var sensor = Sensor.libreStyleSensor(uuid: sensorUID, patchInfo: patchInfo, fram: fram)

                        if let factoryCalibration = sensor.factoryCalibration {
                            let readings = LibreUtility.parseFRAM(calibration: factoryCalibration, pairingTimestamp: sensor.pairingTimestamp, fram: fram)

                            if enableStreaming {
                                let streamingCmd = self.nfcCommand(.enableStreaming, unlockCode: self.unlockCode, patchInfo: patchInfo, sensorUID: sensorUID)
                                let streaminResponse = try? await tag.customCommand(requestFlags: .highDataRate, customCommandCode: Int(streamingCmd.code), customRequestParameters: streamingCmd.parameters)

                                guard let streaminResponse, streaminResponse.count == 6 else {
                                    returnWithError(LibrePairingError.streamingNotEnabled, in: session)
                                    return
                                }

                                let macAddress = Data(streaminResponse.reversed()).hexEncodedString().uppercased()
                                sensor.macAddress = macAddress
                            }

                            returnWithResult(isPaired: true, sensor: sensor, readings: readings.history + readings.trend, in: session)
                            return
                        }

                    default:
                        break
                    }

                    returnWithError(LibrePairingError.unsupportedSensor(type: type.localizedDescription), in: session)
                }
            }
        }
    }

    // MARK: Private

    private let retryCount = 5
    private var enableStreaming: Bool = false
    private let activeContinuation = SingleResumeContinuation<LibrePairingResult>()
    private var session: NFCTagReaderSession?
    private let nfcQueue = DispatchQueue(label: "libre-direct.nfc-queue")
    private let unlockCode: UInt32 = 42

    private func returnWithError(_ error: LibrePairingError, in scan: NFCTagReaderSession?) {
        DirectLog.error("\(error)")
        guard session === scan else { return }

        // Finish before invalidating, or the invalidation callback could report a cancel first.
        activeContinuation.resume(with: .failure(error))

        session?.alertMessage = error.errorDescription ?? error.description
        session?.invalidate()
    }

    private func returnWithResult(isPaired: Bool, sensor: Sensor, readings: [SensorReading], in scan: NFCTagReaderSession) {
        guard session === scan else { return }
        activeContinuation.resume(with: .success(LibrePairingResult(isPaired: isPaired, sensor: sensor, readings: readings)))

        session?.alertMessage = LocalizedString("Scan completed successfully")
        session?.invalidate()
    }

    private func nfcCommand(_ code: Subcommand, unlockCode: UInt32, patchInfo: Data, sensorUID: Data) -> NFCCommand {
        var parameters = Data([code.rawValue])

        var b: [UInt8] = []
        var y: UInt16

        if code == .enableStreaming {
            // Enables Bluetooth on Libre 2. Returns peripheral MAC address to connect to.
            // unlockCode could be any 32 bit value. The unlockCode and sensor Uid / patchInfo
            // will have also to be provided to the login function when connecting to peripheral.
            b = [
                UInt8(unlockCode & 0xFF),
                UInt8((unlockCode >> 8) & 0xFF),
                UInt8((unlockCode >> 16) & 0xFF),
                UInt8((unlockCode >> 24) & 0xFF)
            ]
            y = UInt16(patchInfo[4 ... 5]) ^ UInt16(b[1], b[0])
        } else {
            y = 0x1B6A
        }

        if !b.isEmpty {
            parameters += b
        }

        if code.rawValue < 0x20 {
            let d = Libre2EUtility.usefulFunction(uuid: sensorUID, x: UInt16(code.rawValue), y: y)
            parameters += d
        }

        return NFCCommand(code: 0xA1, parameters: parameters)
    }
}

struct LibrePairingResult {
    let isPaired: Bool
    let sensor: Sensor
    let readings: [SensorReading]
}

enum LibrePairingError: Error {
    case nfcNotAvailable
    case noTagFound
    case noIsoTagFound
    case failedToConnect
    case invalidPatchInfo(patchInfo: String)
    case unsupportedSensor(type: String)
    case failedToRead
    case streamingNotEnabled
    case invalidBuffer
    case canceled
    case unknownError

    // MARK: Internal

    /// Why the system closed the scan sheet. Closing it yourself is not an error to show.
    static func forInvalidation(_ error: Error) -> LibrePairingError {
        (error as? NFCReaderError)?.code == .readerSessionInvalidationErrorUserCanceled ? .canceled : .unknownError
    }
}

extension LibrePairingError: CustomStringConvertible {
    var description: String {
        switch self {
        case .invalidPatchInfo(patchInfo: let patchInfo):
            return "Invalid patchInfo: \(patchInfo)"

        case .unsupportedSensor(type: let type):
            return "Unsupported sensor: \(type)"

        case .nfcNotAvailable:
            return "NFC not available"

        case .noTagFound:
            return "No tag found"

        case .noIsoTagFound:
            return "No ISO tag found"

        case .failedToConnect:
            return "Failed to connect"

        case .failedToRead:
            return "Failed to read"

        case .streamingNotEnabled:
            return "Streaming not enabled"

        case .invalidBuffer:
            return "Invalid buffer"

        case .canceled:
            return "Scan canceled"

        case .unknownError:
            return "Unknown error"
        }
    }
}

extension LibrePairingError: LocalizedError {
    var errorDescription: String? {
        return LocalizedString(description)
    }
}

private struct NFCCommand {
    let code: UInt8
    let parameters: Data
}

private enum Subcommand: UInt8, CustomStringConvertible {
    case activate = 0x1B
    case enableStreaming = 0x1E

    // MARK: Internal

    var description: String {
        switch self {
        case .activate:
            return "activate"
        case .enableStreaming:
            return "enable BLE streaming"
        }
    }
}

#else

class LibreNFC: NSObject {
    func readSensor(enableStreaming: Bool) async throws -> LibrePairingResult {
        fatalError("libre pairing is only available for nfc devices")
    }
}

#endif
