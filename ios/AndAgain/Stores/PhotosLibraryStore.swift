import AndAgainKit
import Photos
import UIKit

/// One album per track in the user's Photos library ("& again · Rex"), for the extra copies someone can
/// ask for. Older tracks have their only originals here: references are PHAsset local identifiers, which are
/// per-device, so a new phone can't find those again.
struct PhotosLibraryStore: PhotoStore {
    func save(_ jpeg: Data, photo: UUID, track: Track, day: Day, capturedAt: Date) async throws -> String {
        // With access to selected photos only, iOS lets the app add photos but not make albums...
        let access = try await authorize()
        return try await add(jpeg, capturedAt: capturedAt, to: access == .limited ? nil : album(for: track))
    }

    // MARK: Extra copies

    /// Where iOS lets the app put copies. An album takes access to the whole library; adding a photo to the
    /// library doesn't.
    enum CopyPlace { case album, library }

    static var copyPlace: CopyPlace? {
        copyPlace(whole: PHPhotoLibrary.authorizationStatus(for: .readWrite),
                  adding: PHPhotoLibrary.authorizationStatus(for: .addOnly))
    }

    private static func copyPlace(whole: PHAuthorizationStatus, adding: PHAuthorizationStatus) -> CopyPlace? {
        switch whole {
        case .authorized: .album
        case .limited: .library
        default: adding == .authorized ? .library : nil
        }
    }

    /// Until iOS has asked this, Settings doesn't offer "Add Photos Only" either.
    static var canAskToAdd: Bool { PHPhotoLibrary.authorizationStatus(for: .addOnly) == .notDetermined }

    /// iOS asks each question once, and answers for the person after that. Importing photos asks the first one
    /// too, so it may have been refused long before anyone wanted an album. Then the smaller one is left.
    static func askForCopies() async -> CopyPlace? {
        var whole = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        var adding = PHPhotoLibrary.authorizationStatus(for: .addOnly)
        // The answers count, and not the status read again: that one may still be the old one right after...
        if whole == .notDetermined {
            whole = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        } else if copyPlace(whole: whole, adding: adding) == nil {
            adding = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        }
        return copyPlace(whole: whole, adding: adding)
    }

    func copy(_ jpeg: Data, of track: Track, capturedAt: Date) async throws {
        guard let place = await Self.askForCopies() else { throw PhotoStoreError.notAuthorized("your photo library") }
        _ = try await add(jpeg, capturedAt: capturedAt, to: place == .album ? album(for: track) : nil)
    }

    private func add(_ jpeg: Data, capturedAt: Date, to album: PHAssetCollection?) async throws -> String {
        let created = Identifier()

        try await PHPhotoLibrary.shared().performChanges {
            let request = PHAssetCreationRequest.forAsset()
            request.addResource(with: .photo, data: jpeg, options: nil)
            request.creationDate = capturedAt
            created.value = request.placeholderForCreatedAsset?.localIdentifier
            if let album, let placeholder = request.placeholderForCreatedAsset {
                PHAssetCollectionChangeRequest(for: album)?.addAssets([placeholder] as NSArray)
            }
        }

        guard let identifier = created.value else { throw PhotoStoreError.notFound }
        return identifier
    }

    func load(_ reference: String) async throws -> Data {
        let access = try await authorize()
        guard let asset = PHAsset.fetchAssets(withLocalIdentifiers: [reference], options: nil).firstObject else {
            // It may just be one of the photos the person didn't select...
            throw access == .limited ? PhotoStoreError.notAuthorized("all your photos") : .notFound
        }
        let options = PHImageRequestOptions()
        options.isNetworkAccessAllowed = true
        options.deliveryMode = .highQualityFormat
        options.version = .current

        return try await withCheckedThrowingContinuation { continuation in
            PHImageManager.default().requestImageDataAndOrientation(for: asset, options: options) { data, _, _, _ in
                if let data { continuation.resume(returning: data) } else { continuation.resume(throwing: PhotoStoreError.unreachable("Photos")) }
            }
        }
    }

    func delete(_ reference: String) async throws {
        _ = try await authorize()
        let assets = PHAsset.fetchAssets(withLocalIdentifiers: [reference], options: nil)
        guard assets.count > 0 else { return }
        do {
            try await PHPhotoLibrary.shared().performChanges { PHAssetChangeRequest.deleteAssets(assets) }
        } catch let error as PHPhotosError where error.code == .userCancelled {
            throw CancellationError()
        }
    }

    private func authorize() async throws -> PHAuthorizationStatus {
        let status = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        guard status == .authorized || status == .limited else {
            throw PhotoStoreError.notAuthorized("your photo library")
        }
        return status
    }

    private func album(for track: Track) async throws -> PHAssetCollection {
        let title = "& again · \(track.name)"
        if let existing = album(named: title) { return existing }
        // Albums made under the app's old name are renamed, so a track never ends up with two...
        if let old = album(named: "and-again · \(track.name)") {
            try await PHPhotoLibrary.shared().performChanges { PHAssetCollectionChangeRequest(for: old)?.title = title }
            return old
        }

        let created = Identifier()
        try await PHPhotoLibrary.shared().performChanges {
            created.value = PHAssetCollectionChangeRequest.creationRequestForAssetCollection(withTitle: title)
                .placeholderForCreatedAssetCollection.localIdentifier
        }
        guard let identifier = created.value,
              let album = PHAssetCollection.fetchAssetCollections(withLocalIdentifiers: [identifier], options: nil).firstObject
        else { throw PhotoStoreError.notFound }
        return album
    }

    private func album(named title: String) -> PHAssetCollection? {
        let options = PHFetchOptions()
        options.predicate = NSPredicate(format: "title = %@", title)
        return PHAssetCollection.fetchAssetCollections(with: .album, subtype: .any, options: options).firstObject
    }
}

/// Carries the placeholder's identifier out of `performChanges`, whose block may run on another
/// thread: a captured `var` can't be mutated there. PhotoKit runs the block once, before returning.
private final class Identifier: @unchecked Sendable {
    var value: String?
}
