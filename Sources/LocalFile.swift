import Foundation

/// Local pages opened in a tab.
enum LocalFile {
  /// What a local page may read: the folder it's in, so it can load its own images and scripts but not the rest of the disk.
  static func readAccess(for file: URL) -> URL {
    file.deletingLastPathComponent()
  }
}
