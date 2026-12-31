import Foundation

extension Notification.Name {
    static let oneBoxSettingsChanged = Notification.Name("OneBoxSettingsChanged")
    static let oneBoxFocusSearch = Notification.Name("OneBoxFocusSearch")
    static let oneBoxWindowPinnedChanged = Notification.Name("OneBoxWindowPinnedChanged")
    static let oneBoxHoverChanged = Notification.Name("OneBoxHoverChanged")
    static let oneBoxHotKeyChanged = Notification.Name("OneBoxHotKeyChanged")
    static let oneBoxImportExistingDownloads = Notification.Name("OneBoxImportExistingDownloads")
    static let oneBoxOpenSettings = Notification.Name("OneBoxOpenSettings")
    static let oneBoxShowAboutSettings = Notification.Name("OneBoxShowAboutSettings")
    static let oneBoxOpenSnippets = Notification.Name("OneBoxOpenSnippets")
    static let oneBoxFocusSnippetsSearch = Notification.Name("OneBoxFocusSnippetsSearch")
    static let oneBoxImportDroppedFiles = Notification.Name("OneBoxImportDroppedFiles")
    static let oneBoxDeleteSelectedDownloadFiles = Notification.Name("OneBoxDeleteSelectedDownloadFiles")
    static let oneBoxDeleteDownloadFile = Notification.Name("OneBoxDeleteDownloadFile")
    static let oneBoxImportTieZHistory = Notification.Name("OneBoxImportTieZHistory")
    static let oneBoxEscapeRequested = Notification.Name("OneBoxEscapeRequested")
}

final class EscapeHandlingResult {
    var handled = false
}
