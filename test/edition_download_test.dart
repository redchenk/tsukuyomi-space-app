import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tsukuyomi_space_app/core/site_client.dart';
import 'package:tsukuyomi_space_app/core/download_catalog.dart';
import 'package:tsukuyomi_space_app/features/site/download_page.dart';

import 'site_archive_pages_test.dart'
    show archiveController, ArchiveSite, mountArchive;

Map<String, dynamic> row() => (jsonDecode(
  File('assets/site/app-releases.json').readAsStringSync(),
) as List).first;
void main() {
  test('Catalogue rejects foreign, mismatched and duplicate installers and incomplete mandatory sets', () {
    final full = DownloadRelease.parse(row())!;
    expect(
      full.files.keys,
      containsAll([...DownloadRelease.requiredFiles, 'ohos']),
    );
    for (final key in DownloadRelease.requiredFiles) {
      final value = row();
      final files = value['assets'] as List;
      final file = files.firstWhere((f) => f['name'] == full.files[key]!.name);
      files.add(file);
      expect(DownloadRelease.parse(value), isNull);
      files.removeLast();
      file['browser_download_url'] =
          'https://example.test/releases/${file['name']}';
      expect(DownloadRelease.parse(value), isNull);
      files.remove(file);
      expect(DownloadRelease.parse(value), isNull);
    }
    for (final key in ['ohosInstall', 'ohosChecksums', 'ohos']) {
      final value = row();
      (value['assets'] as List).removeWhere(
        (f) => f['name'] == full.files[key]!.name,
      );
      expect(DownloadRelease.parse(value)!.files, isNot(contains('ohos')));
      expect(
        DownloadRelease.select([value, row()]).single.files,
        contains('ohos'),
      );
    }
    final incomplete = row();
    (incomplete['assets'] as List).firstWhere(
      (f) => f['name'].endsWith('.hap'),
    )['digest'] = null;
    expect(DownloadRelease.parse(incomplete)!.files, isNot(contains('ohos')));
  });
  test('Public release metadata cannot see or replace the session', () async {
    final api = SiteClient(
      client: MockClient((request) async {
        expect(request.headers, isNot(contains('cookie')));
        return http.Response(
          '{"success":true,"data":{}}',
          200,
          headers: {'set-cookie': 'tsukuyomi_session=unexpected; Path=/'},
        );
      }),
    );
    api.cookie = 'tsukuyomi_session=original';
    await api.request('https://app.example.test', 'GET', '/api/app/releases');
    expect(api.cookie, 'tsukuyomi_session=original');
  });
  testWidgets(
    'Download chooses an exact file, checksums and signing guide, then expands every platform',
    (t) async {
      final data = row();
      final site = ArchiveSite(
        (_, _, _) async => {
          'success': true,
          'data': {
            'releases': [data],
            'source': 'distribution',
            'stale': false,
          },
        },
      );
      final c = await archiveController(site);
      addTearDown(c.dispose);
      final to = <String>[];
      await mountArchive(t, DownloadPage(controller: c, onGo: to.add));
      await t.pumpAndSettle();
      Future<void> tap(Finder f) async {
        await t.ensureVisible(f);
        await t.pumpAndSettle();
        await t.tap(f);
        await t.pumpAndSettle();
      }

      await tap(find.byKey(const ValueKey('platform-ohos')));
      final hap = DownloadRelease.parse(data)!.files['ohos']!;
      expect(find.text(hap.name), findsOneWidget);
      await tap(find.text('文件校验'));
      expect(find.textContaining(hap.digest!), findsOneWidget);
      await tap(find.text('下载鸿蒙自签包'));
      expect(to.single, hap.url.toString());
      await tap(find.text('全部文件'));
      for (final key in [
        'macos',
        'windows',
        'android',
        'ios',
        'ohos',
        'linux',
      ]) {
        expect(find.byKey(ValueKey('download-$key')), findsOneWidget);
      }
      await tap(find.byTooltip('查看移动端对比图'));
      expect(find.byType(InteractiveViewer), findsOneWidget);
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
    },
  );
}
