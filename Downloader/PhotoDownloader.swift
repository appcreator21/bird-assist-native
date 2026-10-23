import BackgroundAssets
import ExtensionFoundation
import StoreKit

/// The system runs this to download the BirdPhotos asset pack from the App Store (Apple-hosted, on demand).
/// The app asks for it with AssetPackManager (BirdAssist/Data/PhotoPack.swift); this only has to say yes.
@main
struct PhotoDownloader: StoreDownloaderExtension {
    func shouldDownload(_ assetPack: AssetPack) -> Bool { true }
}
