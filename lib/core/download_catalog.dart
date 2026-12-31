import 'app_update_release.dart';

/// Installer and optional companion files are always selected from a single
/// verified release. Never infer a file URL from an unchecked API response.
class DownloadRelease {
  const DownloadRelease._(this.tag, this.version, this.published, this.files);
  final String tag;
  final AppVersion version;
  final DateTime published;
  final Map<String, UpdateAsset> files;
  bool get preview => version.pre.isNotEmpty;
  String get url => '$appRepository/releases/tag/$tag';
  static const suffixes = {
    'windows': 'windows-x64-setup.exe',
    'windowsPortable': 'windows-x64.zip',
    'macos': 'macos-universal.dmg',
    'android': 'android-arm64-v8a.apk',
    'androidEmulator': 'android-x86_64.apk',
    'linux': 'linux-x64.deb',
    'linuxPortable': 'linux-x64.tar.gz',
    'ios': 'ios-arm64-unsigned.ipa',
    'ohosInstall': 'OHOS-INSTALL.md',
    'ohosChecksums': 'OHOS-SHA256SUMS.txt',
    'checksums': 'SHA256SUMS.txt',
    'install': 'INSTALL.md',
    'notices': 'THIRD_PARTY_NOTICES.md',
  };
  static const requiredFiles = {
    'windows',
    'macos',
    'android',
    'linux',
    'ios',
    'checksums',
    'install',
    'notices',
  };
  static DownloadRelease? parse(dynamic value) {
    if (value is! Map ||
        value['draft'] != false ||
        value['prerelease'] is! bool ||
        value['published_at'] is! String) {
      return null;
    }
    final tag = value['tag_name'];
    if (tag is! String ||
        !RegExp(
          r'^v\d{1,3}\.\d{1,3}\.\d{1,3}(?:-[A-Za-z0-9][A-Za-z0-9.-]{0,59})?$',
        ).hasMatch(tag)) {
      return null;
    }
    final version = AppVersion.parse(tag);
    final published = DateTime.tryParse(value['published_at']);
    final raw = value['assets'];
    if (version == null ||
        published == null ||
        raw is! List ||
        raw.length > 100 ||
        value['prerelease'] != version.pre.isNotEmpty ||
        value['html_url'] != '$appRepository/releases/tag/$tag') {
      return null;
    }
    final assets = raw.whereType<Map>();
    final files = <String, UpdateAsset>{};
    for (final part in suffixes.entries) {
      final suffix = part.value;
      final name = suffix.endsWith('.md') || suffix.endsWith('.txt')
          ? suffix
          : 'tsukuyomi-space-${version.base}-$suffix';
      final found = assets.where((f) => f['name'] == name);
      if (found.length != 1) continue;
      final file = UpdateAsset.parse(found.single, tag, name);
      if (file != null) files[part.key] = file;
    }
    if (!requiredFiles.every(files.containsKey)) return null;
    if (files.containsKey('ohosInstall') &&
        files.containsKey('ohosChecksums')) {
      final pattern = RegExp(
        '^tsukuyomi-space-${RegExp.escape(version.base)}-[1-9][0-9]{0,8}-ohos-arm64-unsigned\\.hap\$',
      );
      final matches = assets.where(
        (v) => v['name'] is String && pattern.hasMatch(v['name']),
      );
      if (matches.length == 1) {
        final file = UpdateAsset.parse(
          matches.single,
          tag,
          matches.single['name'],
        );
        if (file?.digest != null) files['ohos'] = file!;
      }
    }
    return DownloadRelease._(tag, version, published, Map.unmodifiable(files));
  }

  static List<DownloadRelease> select(dynamic values) {
    if (values is! List) return const [];
    final unique = <String, DownloadRelease>{};
    for (final raw in values.take(20)) {
      final release = parse(raw);
      if (release == null) continue;
      final previous = unique[release.tag];
      if (previous == null ||
          !previous.files.containsKey('ohos') &&
              release.files.containsKey('ohos')) {
        unique[release.tag] = release;
      }
    }
    final sorted = unique.values.toList()
      ..sort((a, b) {
        final order = b.version.compareTo(a.version);
        return order == 0 ? b.published.compareTo(a.published) : order;
      });
    return sorted;
  }
}
