// Where did a picture come from? Pure Dart, unit tested.

/// Folders that hold pictures other people SENT you (chat apps, downloads).
/// Their date is when you received them, not when anything happened to you,
/// so they are not evidence of your day. Camera and screenshot folders are.
const _receivedFolders = [
  'whatsapp', 'telegram', 'signal', 'messenger', 'instagram', 'snapchat', 'download', 'bluetooth',
  'quick share', 'nearby share', 'received', 'sharechat', 'facebook',
];

/// True if [relativePath] (e.g. "Android/media/com.whatsapp/WhatsApp/Media/WhatsApp Images/")
/// is a folder of received pictures.
bool isReceivedMedia(String relativePath) {
  final p = relativePath.toLowerCase();
  return _receivedFolders.any(p.contains);
}
