//
//  MealPhotos.swift
//  DOSBTSApp
//

import Combine
import GRDB
import UIKit

// MARK: - MealPhotos

/// The small photo of a meal. It stays on this phone: not in the backup, never uploaded or exported.
enum MealPhotos {
    static let maxDimension: CGFloat = 800

    /// Files are written and removed in the order they were asked for.
    private static let queue = DispatchQueue(label: "dosbts.meal-photos", qos: .utility)

    private static let defaultDirectory = URL.applicationSupportDirectory.appending(path: "MealPhotos", directoryHint: .isDirectory)

    static func save(_ photo: Data, for mealID: UUID, in directory: URL = defaultDirectory) {
        queue.async {
            do {
                var directory = directory
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                var values = URLResourceValues()
                values.isExcludedFromBackup = true
                try directory.setResourceValues(values)
                try photo.write(to: file(mealID, in: directory), options: .atomic)
            } catch {
                DirectLog.error("Meal photo not saved: \(error)")
            }
        }
    }

    static func delete(for mealID: UUID, in directory: URL = defaultDirectory) {
        queue.async {
            let file = file(mealID, in: directory)
            guard FileManager.default.fileExists(atPath: file.path) else { return }
            do {
                try FileManager.default.removeItem(at: file)
            } catch {
                DirectLog.error("Meal photo not deleted: \(error)")
            }
        }
    }

    static func load(for mealID: UUID, in directory: URL = defaultDirectory) async -> Data? {
        await withCheckedContinuation { continuation in
            queue.async { continuation.resume(returning: try? Data(contentsOf: file(mealID, in: directory))) }
        }
    }

    /// Deletes photos whose meal is not there, for example because saving it failed. Never one
    /// of the last day: its meal may still be on its way into the database.
    static func deleteOrphans(keeping mealIDs: Set<UUID>, in directory: URL = defaultDirectory, now: Date = Date()) {
        queue.async {
            let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
            for file in files {
                guard let id = UUID(uuidString: file.deletingPathExtension().lastPathComponent), !mealIDs.contains(id),
                      let saved = try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate,
                      now.timeIntervalSince(saved) > 24 * 60 * 60
                else { continue }
                try? FileManager.default.removeItem(at: file)
            }
        }
    }

    private static func file(_ mealID: UUID, in directory: URL) -> URL {
        directory.appending(path: "\(mealID.uuidString).jpg")
    }
}

// MARK: - Middleware

func mealPhotoMiddleware() -> Middleware<DirectState, DirectAction> {
    return { _, action, _ in
        switch action {
        case .startup:
            DataStore.shared.deleteOrphanedMealPhotos()

        // Cross-middleware: foodCorrectionStoreMiddleware saves the meal itself.
        case .saveMealWithCorrections(meal: let meal, corrections: _, photo: let photo):
            if let photo {
                MealPhotos.save(photo, for: meal.id)
            }

        case .deleteMealEntry(mealEntry: let meal):
            MealPhotos.delete(for: meal.id)

        default:
            break
        }

        return Empty().eraseToAnyPublisher()
    }
}

private extension DataStore {
    func deleteOrphanedMealPhotos() {
        dbQueue?.asyncRead { asyncDB in
            do {
                let ids = try MealEntry.select(Column(MealEntry.Columns.id.name), as: String.self).fetchAll(asyncDB.get())
                MealPhotos.deleteOrphans(keeping: Set(ids.compactMap(UUID.init(uuidString:))))
            } catch {
                // Without the list of meals nothing may be deleted.
                DirectLog.error("Meal photos not checked: \(error)")
            }
        }
    }
}
