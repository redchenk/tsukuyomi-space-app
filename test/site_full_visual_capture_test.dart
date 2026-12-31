import 'dart:io';
import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tsukuyomi_space_app/core/app_update_controller.dart';
import 'package:tsukuyomi_space_app/features/site/site_mobile_navigation.dart';
import 'package:tsukuyomi_space_app/core/models.dart';
import 'package:tsukuyomi_space_app/features/pixel/pixel_document.dart';
import 'package:tsukuyomi_space_app/features/room/room_controller.dart';
import 'package:tsukuyomi_space_app/main.dart';

import 'package:tsukuyomi_space_app/features/site/site_search.dart';

import 'support/fakes.dart';
import 'support/payment_site.dart';
import 'support/site_capture_fonts.dart';

const _origin = 'https://native-visual.example';
const _cookie = 'tsukuyomi_session=visual.local.session';
const _account = Account('visual-admin', '月下旅人', role: 'admin');
const _routes = [
  '/access',
  '/hub',
  '/about',
  '/room/settings',
  '/picks',
  '/mine',
  '/pages',
  '/online',
  '/stage',
  '/articles/42',
  '/plaza',
  '/login',
  '/register',
  '/room/shared/preview-27',
  '/delete-account',
  '/wiki',
  '/wiki?chapter=walk',
  '/wiki/characters/yachiyo',
  '/drift',
  '/design-system',
  '/download',
  '/apply',
  '/reality',
  '/privacy',
  '/friend-links',
  '/friend-links/apply',
  '/fushi/connect',
  '/fushi/astrbot/callback',
  '/live2d',
  '/gallery',
  '/editor',
  '/pixel',
  '/user',
  '/users/visual-admin',
  '/notifications',
  '/growth',
  '/payments',
  '/attachments',
  '/chatroom',
  '/game',
  '/game/kaguya-run',
  '/game/gomoku',
  '/admin',
  '/admin?tab=drift',
  '/admin/account-deletions',
  '/admin/play-testing',
  '/terminal',
  '/gallery/manage',
  '/conversations',
];
const _pictures = {
  '/fixtures/iroha.png': 'assets/edition/portraits/still-iroha.webp',
  '/fixtures/terukoto.png': 'assets/edition/portraits/still-terukoto.webp',
};
Iterable<NetworkImage> get _pictureKeys sync* {
  for (final path in _pictures.keys) {
    yield NetworkImage('$_origin$path');
    yield NetworkImage('$_origin$path', headers: const {'Cookie': _cookie});
  }
}

Iterable<ImageProvider<Object>> _fixtureProviders(NetworkImage key) sync* {
  yield key;
  // Image.network uses exact widths. The phone gallery uses two
  // columns (171px), the phone attachment manager one (354px).
  // Reader and avatar cache keys below use the fit policy instead.
  for (final width in [277, 171, 354, 257, 292, 100, 200, 210, 211, 226]) {
    yield ResizeImage(key, width: width);
  }
  for (final width in [354, 1140, 1168, 760, 680]) {
    yield ResizeImage(key, width: width, policy: ResizeImagePolicy.fit);
  }
  yield ResizeImage(key, width: 175);
  // Friend-link cards: (1280 - 64 - 32) / 3 and 390 - 28.
  for (final width in [362, 395]) {
    yield ResizeImage(
      key,
      width: width,
      height: 170,
      policy: ResizeImagePolicy.fit,
    );
  }
  for (final size in [
    22,
    26,
    28,
    29,
    32,
    34,
    36,
    40,
    44,
    52,
    56,
    60,
    64,
    68,
    70,
    76,
    80,
    84,
    88,
    96,
  ]) {
    yield ResizeImage(
      key,
      width: size,
      height: size,
      policy: ResizeImagePolicy.fit,
    );
  }
}

const _categories = [
  {'id': 1, 'name': '公告'},
  {'id': 2, 'name': '其他'},
  {'id': 3, 'name': '月下故事'},
];

class _VisualSite extends PaymentFixtureSite {
  final unhandled = <String>[];
  final _pixel = _pixelSnapshot();

  static Map<String, dynamic> _pixelSnapshot() {
    final pixels = List<int>.filled(32 * 18, -1);
    for (var y = 2; y < 16; y++) {
      for (var x = 9; x < 23; x++) {
        final dx = x - 16, dy = y - 9;
        if (dx * dx + dy * dy < 48 &&
            (x - 20) * (x - 20) + (y - 6) * (y - 6) >= 36) {
          pixels[y * 32 + x] = 1;
        }
      }
    }
    return PixelSnapshot(
      width: 32,
      height: 18,
      pixels: pixels,
      palette: const ['#15213a', '#ffe7a2', '#d5c4ff'],
      background: '#15213a',
    ).toJson();
  }

  Map<String, dynamic> get _profile => {
    'id': _account.id,
    'username': _account.username,
    'role': _account.role,
    'email': 'traveler@example.com',
    'bio': '把月光、故事与日常，收藏在这一方小小的空间。',
    'avatar': '/fixtures/iroha.png',
    'created_at': '2026-06-01T10:00:00Z',
    'has_real_email': true,
    'oauth_accounts': [],
  };

  Map<String, dynamic> _asset(int id, String title, String picture) => {
    'id': id,
    'title': title,
    'mime_type': 'image/png',
    'size': 245760,
    'preview_url': picture,
    'access_url': picture,
    'markdown_url': picture,
    'owner_id': _account.id,
    'owner_username': _account.username,
    'owner_avatar_url': '$_origin/fixtures/iroha.png',
    'created_at': '2026-09-29T11:30:00Z',
    'metadata': {'fileName': '$title.png', 'alt': title},
  };

  @override
  Future<Map<String, dynamic>> request(
    String site,
    String method,
    String path, [
    Map<String, dynamic>? body,
  ]) async {
    if (site != _origin) {
      throw StateError('Visual fixture received an external origin: $site');
    }
    if (path.startsWith('/api/payments/')) {
      return super.request(site, method, path, body);
    }
    final uri = Uri.parse(
      path
          .replaceFirst(RegExp(r'^/api/live/\d+'), '/api')
          .replaceFirst(
            RegExp(r'^/api/user/articles/live/\d+'),
            '/api/user/articles',
          ),
    );
    final assets = [
      _asset(7, '月读空间 · 伊吕波', '/fixtures/iroha.png'),
      _asset(8, '与你相遇的季节', '/fixtures/terukoto.png'),
    ];
    final data = switch (uri.path) {
      '/api/settings' => {
        'siteTitle': '月读空间',
        'newYear2027Enabled': const bool.fromEnvironment('CAPTURE_NEW_YEAR'),
        'visitPopupEnabled': false,
        'sakuraEffect': false,
        'scanlineEffect': false,
        'siteAnnouncement': '关于新增官方API直供模式的通知',
      },
      '/api/play-testing' => {
        'registrationOpen': true,
        'consentVersion': '2026-10-23',
      },
      '/api/app/releases' => {
        'source': 'distribution',
        'stale': false,
        'releases': jsonDecode(
          File('assets/site/app-releases.json').readAsStringSync(),
        ),
      },
      '/api/drift' => {
        'items': [
          {
            'id': 8,
            'nickname': '月下的旅人',
            'recipient_id': _account.id,
            'user_id': 'other',
            'content': '今晚，湖边的樱花开了。你喜欢的那盏灯还亮着。',
            'bookmarked': 1,
            'status': 'approved',
            'created_at': '2026-12-30',
          },
        ],
        'page': 1,
        'total': 1,
        'totalPages': 1,
      },
      '/api/articles/42' => {
        'id': 42,
        'cover_image': '/fixtures/terukoto.png',
        'title': '在月读空间，记录与你相遇的故事',
        'excerpt': '给日常留一点月光。',
        'category': '其他',
        'author_username': '月下旅人',
        'content_format': 'markdown',
        'content': '## 月光下的日记\n\n后来再经过那座桥，已经是初冬了。风把细小的雪吹到路灯下，像浮动的星光。\n\n## 另一天\n\n今晚也一起看月亮吧。',
        'created_at': '2026-11-04T11:04:00Z',
      },
      '/api/articles/42/messages' => [],
      '/api/articles/42/open' ||
      '/api/user/bookmarks/42/status' ||
      '/api/user/article-likes/42/status' => {},
      '/api/articles' => [
        {
          'id': 42,
          'cover_image': '/fixtures/terukoto.png',
          'title': '在月读空间，记录与你相遇的故事',
          'excerpt': '给日常留一点月光。',
          'category': '其他',
          'author': '月下旅人',
        },
      ],
      '/api/messages' => [
        {
          'id': 9,
          'author': '月下旅人',
          'content': '今晚也有月光陪伴。',
          'created_at': '2026-10-24T10:00:00Z',
        },
      ],
      '/api/messages/liked' ||
      '/api/messages/topics' => <Map<String, dynamic>>[],
      '/api/stats' => {'messages': 1, 'articles': 1},
      '/api/user/library' => {
        'items': [
          for (final a in assets) {...a, 'kind': 'image'},
        ],
        'totals': {'liked': 1, 'saved': 2, 'works': 8},
        'page': 1,
        'pages': 1,
      },
      '/api/user/article-reactions' => [
        for (final id in (uri.queryParameters['ids'] ?? '').split(','))
          {'id': id, 'liked': false, 'bookmarked': false, 'like_count': 12},
      ],
      '/api/hub-preview' => {
        'gallery': assets.first,
        'highlights': [
          ...assets,
          {...assets.first, 'id': 9},
        ],
        'article': {
          'id': 42,
          'cover_image': '/fixtures/terukoto.png',
          'title': '在月读空间，记录与你相遇的故事',
          'excerpt': '给日常留一点月光。',
          'category': '其他',
        },
        'messages': <Map<String, dynamic>>[],
        'stats': {'todayViews': 31, 'totalViews': 1234},
      },
      '/api/user/public/visual-admin' => {
        'user': {..._profile, 'username': 'visual-admin', 'nickname': '月下旅人'},
        'viewer': {'isSelf': true, 'isFollowing': false},
        'stats': {
          'articles': 2,
          'followers': 12,
          'following': 5,
          'totalViews': 1042,
        },
        'articles': [
          {
            'id': 42,
            'title': '在月读空间，记录与你相遇的故事',
            'category': '月下故事',
            'excerpt': '愿每一个闪着光的晚上，都有一句晚安。',
            'cover_image': '/fixtures/terukoto.png',
            'published_at': '2026-12-30',
            'read_time': '4分',
            'view_count': 814,
          },
          {
            'id': 36,
            'title': '海边的风和远处的灯',
            'category': '其他',
            'cover_image': '/fixtures/iroha.png',
            'published_at': '2026-12-28',
            'read_time': 2,
            'view_count': 228,
          },
        ],
      },
      '/api/user/notifications' => [
        {
          'id': 2,
          'title': '你的文章有了新回复',
          'content': '我也很喜欢那场海边的演出。',
          'type': 'article_comment',
          'actor_avatar': '/fixtures/iroha.png',
          'actor_username': '星海来信',
          'link': '/articles/42',
          'created_at': '2026-12-31T13:34:00Z',
          'unread': true,
        },
        {
          'id': 1,
          'title': '投稿已发布',
          'type': 'article_approved',
          'content': '《在月读空间，记录与你相遇的故事》已发布。',
          'created_at': '2026-12-30T15:30:00Z',
          'link': '/articles/42',
          'unread': false,
        },
      ],
      '/api/assets/uploads' => [],
      '/api/assets' => {
        'assets': [
          ...assets,
          {
            'id': 16,
            'original_name': '月下故事.pdf',
            'mime_type': 'application/pdf',
            'size': 283352,
            'url': '/fixtures/article.pdf',
            'created_at': '2026-12-30',
          },
        ],
        'pagination': {'total': 3, 'totalPages': 1, 'page': 1},
      },
      '/api/chatroom/lobby/sync' => {
        'cursor': 'chat:3',
        'packets': [
          {
            'type': 'snapshot',
            'messages': [
              {
                'id': 1,
                'createdAt': 1798764300000,
                'userId': 'hana',
                'nickname': '花火',
                'level': 4,
                'avatar': '/fixtures/iroha.png',
                'content': '新年倒计时要开始啦，大家今晚都在哪里？',
              },
              {
                'id': 2,
                'createdAt': 1798764360000,
                'userId': 'visual-admin',
                'nickname': '月下旅人',
                'level': 3,
                'avatar': '/fixtures/terukoto.png',
                'content': '我刚回到月读空间。@八千代 一起来看烟花吧！',
              },
              {
                'id': 3,
                'createdAt': 1798764420000,
                'content': '我来啦，给我留个能看清天空的位置。',
              },
            ],
          },
          {
            'type': 'presence',
            'members': [
              {'id': 'hana', 'name': '花火'},
              {'id': 'visual-admin', 'name': '月下旅人'},
            ],
          },
          {'type': 'activity', 'channel': 'games'},
        ],
      },
      '/api/user/notifications/unread-count' => {'count': 3},
      '/api/stats/view' => {'todayViews': 31, 'totalViews': 1234},
      '/api/user/profile' || '/api/moderation/me' => _profile,
      '/api/user/articles' => [
        {
          'id': 42,
          'cover_image': '/fixtures/terukoto.png',
          'title': '在月读空间，记录与你相遇的故事',
          'status': 'published',
          'view_count': 314,
        },
        {'id': 43, 'title': '九月的月下日记', 'status': 'draft', 'view_count': 0},
      ],
      '/api/messages/mine' || '/api/user/bookmarks' => <Map<String, dynamic>>[],
      '/api/pixel-art/manage' => <Map<String, dynamic>>[],
      '/api/article-categories' ||
      '/api/moderation/article-categories' => _categories,
      '/api/growth/public' => [
        {'userId': _account.id, 'level': 3},
      ],
      '/api/growth/me' => {
        'summary': {'level': 3, 'title': '月下同行'},
        'level': {
          'level': 3,
          'title': '月下同行',
          'totalXp': 288,
          'nextLevel': {'level': 4, 'title': '心声共鸣', 'minXp': 420},
          'progressXp': 108,
          'requiredXp': 240,
          'progressPercent': 45,
        },
        'streak': {'current': 5, 'longest': 8},
        'today': {
          'completed': 1,
          'total': 4,
          'tasks': [
            {'key': 'checkin', 'path': '/growth', 'xp': 10, 'completed': true},
            {'key': 'daily_share', 'path': '/growth', 'xp': 15},
            {
              'key': 'daily_gallery_upload',
              'path': '/gallery/manage',
              'xp': 20,
              'type': 'rotating',
            },
            {'key': 'daily_chatroom', 'path': '/chatroom', 'xp': 5},
          ],
        },
        'referral': {'inviteCode': 'MOONDEMO01'},
        'recentEvents': [
          {'key': 'checkin', 'date': '2026-12-31', 'xp': 10},
          {'key': 'article_like', 'date': '2026-12-30', 'xp': 2},
        ],
        'levels': [
          for (final (index, minXp) in const [
            0,
            60,
            180,
            420,
            800,
            1400,
            2200,
            3200,
            8000,
          ].indexed)
            {'level': index + 1, 'minXp': minXp, 'reached': index < 3},
        ],
      },
      '/api/friend-links/mine' => [],
      '/api/friend-links' => [
        {
          'id': 1,
          'name': '月之书架',
          'url': 'https://tblog.mmzhiku.xyz/',
          'description': '收集动画、音乐和那些让人心动的瞬间。',
          'avatar_url': '/fixtures/iroha.png',
          'screenshot_url': '/fixtures/iroha.png',
          'has_backlink': true,
          'monitor_status': 'online',
          'response_time_ms': 123,
          'last_checked_at': '2026-09-30T08:00:00Z',
        },
        {
          'id': 2,
          'name': '星海来信',
          'url': 'https://2x.nz/',
          'description': '在星海里写下日常，也期待与你交换故事。',
          'avatar_url': '/fixtures/terukoto.png',
          'screenshot_url': '/fixtures/terukoto.png',
          'has_backlink': true,
          'monitor_status': 'online',
          'response_time_ms': 86,
          'last_checked_at': '2026-09-30T08:00:00Z',
        },
        {
          'id': 3,
          'name': '月下漫游',
          'url': 'https://redchenk.com/',
          'description': '把遇见的风景留在这里。',
          'monitor_status': 'online',
        },
      ],
      '/api/articles/discovery/session' => {},
      '/api/content-analysis/status' => {'enabled': false},
      '/api/content-analysis/topics/plaza' ||
      '/api/content-analysis/topics/gallery' => [],
      '/api/assets/gallery-likes' => [
        for (final id in (uri.queryParameters['ids'] ?? '').split(','))
          {
            'id': id,
            'like_count': id == '7' ? 1 : 0,
            'viewer_liked': id == '7',
          },
      ],
      '/api/assets/gallery' || '/api/assets/gallery/public' => {
        'assets': uri.queryParameters['limit'] == '1'
            ? [assets[uri.queryParameters['random'] == '1' ? 1 : 0]]
            : assets,
        'pagination': {'page': 1, 'totalPages': 1, 'total': assets.length},
      },
      '/api/pixel-art/gallery' => [
        {
          ..._pixel,
          'id': 'visual-moon',
          'title': '一弯新月',
          'description': '今晚也有月光陪伴。',
          'author_id': _account.id,
          'author': _account.username,
          'likes': 12,
          'viewer_liked': false,
          'created_at': '2026-09-29T12:00:00Z',
        },
      ],
      '/api/account-deletion/me' => <String, dynamic>{},
      '/api/room/chat' => [
        {
          'role': 'user',
          'content': '我们一起去看月亮吧。',
          'created_at': '2026-12-30T14:00:00Z',
        },
        {
          'role': 'assistant',
          'content': '带上小灯，沿着水边走。今天的月亮一定很亮。',
          'created_at': '2026-12-30T14:00:05Z',
        },
      ],
      '/api/room/shares/preview-27' => {
        'shareKey': 'preview-27',
        'title': '与八千代的一次对话',
        'userMessage': '我们一起去看月亮吧。',
        'assistantMessage': '带上小灯，沿着水边走。今天的月亮一定很亮。',
        'author': '月下旅人',
        'createdAt': '2026-12-30T14:00:00Z',
        'scene': {'weather': 'clear', 'timePhase': 'night'},
      },
      '/api/auth/terminal-session' => {
        'scope': 'admin',
        'role': 'super_admin',
        'username': '月下旅人',
        'id': 'visual-admin',
      },
      '/api/admin/stats' => {
        'users': 26,
        'todayViews': 561,
        'articles': 82,
        'daily': [
          for (int i = 1; i <= 7; i++)
            {
              'day': '2026-12-${24 + i}',
              'accounts': i + 10,
              'visits': i * 20 + 56,
            },
        ],
      },
      '/api/admin/content-analysis/overview' => {'enabled': false},
      '/api/moderation/drift' => {'bottles': [], 'replies': []},
      '/api/admin/play-testing' => {
        'items': [
          {
            'id': 72,
            'email': 'tester@example.test',
            'device': 'Android',
            'android_version': '16',
            'status': 'pending',
            'consent_version': '2026-10-23',
            'created_at': '2026-12-29T14:00:00Z',
          },
        ],
        'page': 1,
        'total': 1,
        'totalPages': 1,
      },
      '/api/admin/play-testing/settings' => {
        'registrationOpen': true,
        'joinUrl': '',
      },
      '/api/admin/play-testing/invitation-settings' => {
        'actionUrl': 'https://example.test/invitation',
      },
      '/api/admin/account-deletions' => {
        'items': [],
        'page': 1,
        'total': 0,
        'totalPages': 1,
      },
      '/api/moderation/summary' => {
        'articles': {'all': 2},
        'messages': {'all': 8},
        'gallery': {'all': 2},
        'attachments': {'all': 3},
        'pendingMessages': 1,
      },
      '/api/moderation/articles' => {
        'items': [
          {
            'id': 42,
            'title': '在月读空间，记录与你相遇的故事',
            'status': 'published',
            'category': '月下故事',
            'created_at': '2026-09-29T12:00:00Z',
          },
          {
            'id': 43,
            'title': '九月的月下日记',
            'status': 'draft',
            'category': '其他',
            'created_at': '2026-09-28T12:00:00Z',
          },
        ],
        'pagination': {'page': 1, 'totalPages': 1, 'total': 2},
      },
      _ => null,
    };
    if (data == null) {
      unhandled.add('$method $path');
      throw StateError('Missing visual fixture: $method $path');
    }
    return {
      'success': true,
      'data': data,
      if (uri.path == '/api/user/notifications') ...{
        'unread': 1,
        'pagination': {'total': 2, 'totalPages': 1, 'page': 1},
      },
      if (uri.path == '/api/pixel-art/gallery') 'pagination': {'total': 1},
    };
  }
}

// Resolve mock image URLs entirely from existing bundled artwork. This also
// preserves the actual Image.network layout without requesting any server.
Future<void> _cacheFixtureImages() async {
  for (final entry in _pictures.entries) {
    final bytes = await rootBundle.load(entry.value);
    final codec = await ui.instantiateImageCodec(
      bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes),
    );
    try {
      final frame = await codec.getNextFrame();
      try {
        // NetworkImage cache keys include headers. Gallery images carry the
        // session cookie, while profile and friend-link images do not.
        for (final key in _pictureKeys.where(
          (key) => key.url == '$_origin${entry.key}',
        )) {
          for (final provider in _fixtureProviders(key)) {
            final cacheKey = await provider.obtainKey(ImageConfiguration.empty);
            PaintingBinding.instance.imageCache.evict(cacheKey);
            ui.Image image = frame.image.clone();
            if (provider is ResizeImage) {
              // Match native decode bounds: retaining one full-resolution
              // bitmap per avatar size evicts the fixtures before capture.
              final ratio = frame.image.height / frame.image.width;
              final width = provider.width!;
              final scaled = await ui.instantiateImageCodec(
                bytes.buffer.asUint8List(
                  bytes.offsetInBytes,
                  bytes.lengthInBytes,
                ),
                targetWidth: width,
                targetHeight: (width * ratio).round().clamp(1, 4096),
              );
              try {
                image.dispose();
                image = (await scaled.getNextFrame()).image;
              } finally {
                scaled.dispose();
              }
            }
            final decoded = image;
            PaintingBinding.instance.imageCache.putIfAbsent(
              cacheKey,
              () => OneFrameImageStreamCompleter(
                Future.value(ImageInfo(image: decoded)),
              ),
            );
          }
        }
      } finally {
        frame.image.dispose();
      }
    } finally {
      codec.dispose();
    }
  }
  await Future<void>.delayed(Duration.zero);
}

void main() {
  // Local visual review only; no golden baselines or native media/model loads.
  // flutter test test/site_full_visual_capture_test.dart --dart-define=CAPTURE_UI=true
  testWidgets(
    'capture native site routes with system fonts at desktop and mobile sizes',
    (tester) async {
      await tester.runAsync(loadSiteCaptureFonts);
      SharedPreferences.setMockInitialValues({'app-update.automatic': false});
      addTearDown(() async {
        for (final key in _pictureKeys) {
          for (final provider in _fixtureProviders(key)) {
            PaintingBinding.instance.imageCache.evict(
              await provider.obtainKey(ImageConfiguration.empty),
            );
          }
        }
      });
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      for (final size in [const Size(1280, 900), const Size(390, 844)]) {
        tester.view.physicalSize = size;
        final form = size.width > 860 ? 'desktop' : 'mobile';
        for (final path in _routes.where((path) {
          const routes = String.fromEnvironment('CAPTURE_ROUTES');
          return routes.isEmpty || routes.split(',').contains(path);
        })) {
          final updates = AppUpdateController(
            preferences: await SharedPreferences.getInstance(),
          );
          final site = _VisualSite();
          final storage = MemoryStorage()
            ..value = const RoomSettings(siteUrl: _origin);
          storage.drafts['app-theme'] = const String.fromEnvironment(
            'CAPTURE_THEME',
            defaultValue: 'light',
          );
          storage.drafts['site-language'] = const String.fromEnvironment(
            'CAPTURE_LANGUAGE',
            defaultValue: 'zh',
          );
          final room = RoomController(
            storage: storage,
            site: site,
            chat: FakeChat(),
            voice: SilentVoice(),
          );
          try {
            await room.initialize();
            if (!['/login', '/register'].contains(path)) {
              room.account = path.startsWith('/admin')
                  ? const Account('visual-admin', '月下旅人', role: 'super_admin')
                  : _account;
              room.sessionVerified = true;
              site.userId = _account.id;
              site.cookie = _cookie;
            }
            // The wiki can evict earlier images from Flutter's bounded cache.
            // Each route starts with freshly decoded local mock images.
            await tester.runAsync(_cacheFixtureImages);
            await tester.pumpWidget(
              RepaintBoundary(
                key: const Key('site-capture'),
                child: TsukuyomiApp(
                  controller: room,
                  updates: updates,
                  initialPath: path == '/fushi/connect'
                      ? Uri(
                          path: path,
                          queryParameters: {
                            'client_id': 'tsukuyomi-fushi-astrbot',
                            'redirect_uri':
                                'https://yachiyo.hk/fushi/astrbot/callback',
                            'state': 'preview-only',
                            'scope': 'fushi:read fushi:reply fushi:events',
                          },
                        ).toString()
                      : path,
                  loadNative: false,
                ),
              ),
            );
            await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 350)),
            );
            await tester.pumpAndSettle(
              const Duration(milliseconds: 50),
              EnginePhase.sendSemanticsUpdate,
              const Duration(seconds: 60),
            );
            await tester.runAsync(() async {
              // Backgrounds set through a BoxDecoration do not create
              // Image widgets. Wait for their local assets as well.
              for (final box in tester.widgetList<DecoratedBox>(
                find.byType(DecoratedBox),
              )) {
                final decoration = box.decoration;
                if (decoration is! BoxDecoration) continue;
                final provider = decoration.image?.image;
                if (provider is AssetImage) {
                  await precacheImage(
                    provider,
                    tester.element(find.byType(MaterialApp)),
                  );
                }
              }
              for (final uiImage in tester.widgetList<Image>(
                find.byType(Image),
              )) {
                ImageProvider provider = uiImage.image;
                if (provider is ResizeImage) provider = provider.imageProvider;
                if (provider is AssetImage) {
                  await precacheImage(
                    uiImage.image,
                    tester.element(find.byType(MaterialApp)),
                  );
                }
              }
            });
            await tester.pumpAndSettle();
            if (path == '/editor') {
              await tester.enterText(
                find.byKey(const ValueKey('editor-title')),
                '月光下的原生预览',
              );
              await tester.enterText(
                find.byKey(const ValueKey('editor-content')),
                '## 湖边的第一盏灯\n\n这是一段中文正文，**加粗文字**和列表应当正确显示。\n\n- 主舞台直接进入原生编辑器\n- 中文输入、粘贴与草稿保存同步',
              );
              if (form == 'mobile') {
                await tester.tap(find.widgetWithText(ChoiceChip, '预览'));
              }
              await tester.pump(const Duration(milliseconds: 520));
              tester.testTextInput.hide();
              await tester.pumpAndSettle();
            }
            expect(tester.takeException(), isNull, reason: '$path ($form)');
            expect(site.unhandled, isEmpty, reason: '$path ($form)');
            if (const [
              '/gallery',
              '/friend-links',
              '/attachments',
              '/users/visual-admin',
              '/user',
              '/articles/42',
            ].contains(path)) {
              final fixtureImages = find.byWidgetPredicate((widget) {
                if (widget is! Image) return false;
                var provider = widget.image;
                if (provider is ResizeImage) provider = provider.imageProvider;
                if (provider is! NetworkImage) return false;
                return provider.url.startsWith('$_origin/fixtures/');
              });
              expect(
                find.descendant(
                  of: fixtureImages,
                  matching: find.byWidgetPredicate(
                    (widget) => widget is RawImage && widget.image != null,
                  ),
                ),
                findsWidgets,
                reason: '$path ($form) must capture loaded images',
              );
            }
            if (path == '/gallery') {
              for (final id in [7, 8]) {
                expect(
                  find.descendant(
                    of: find.byKey(ValueKey('gallery-preview-$id')),
                    matching: find.byWidgetPredicate(
                      (widget) => widget is RawImage && widget.image != null,
                    ),
                  ),
                  findsOneWidget,
                  reason: 'Gallery thumbnail $id ($form) must be decoded',
                );
              }
            }
            final boundary = tester.renderObject<RenderRepaintBoundary>(
              find.byKey(const Key('site-capture')),
            );
            await tester.runAsync(() async {
              final image = await boundary.toImage(pixelRatio: 1);
              try {
                final bytes = await image.toByteData(
                  format: ui.ImageByteFormat.png,
                );
                const outputDir = String.fromEnvironment(
                  'CAPTURE_DIR',
                  defaultValue: 'artifacts/native-site-parity',
                );
                final output = File(
                  '$outputDir/${path.substring(1)}-$form.png',
                );
                await output.parent.create(recursive: true);
                await output.writeAsBytes(
                  bytes!.buffer.asUint8List(
                    bytes.offsetInBytes,
                    bytes.lengthInBytes,
                  ),
                );
              } finally {
                image.dispose();
              }
            });
            if (path == '/hub') {
              final root = tester.element(find.byType(Scaffold).first);
              final done = showSiteSearch(root, room, (_) {});
              await tester.pumpAndSettle();
              await tester.runAsync(() async {
                for (final cover in [
                  'star-study',
                  'gallery-yachiyo',
                  'wiki-study',
                  'plaza-gathering',
                ]) {
                  await precacheImage(
                    AssetImage('assets/edition/search/$cover.webp'),
                    root,
                  );
                }
              });
              await tester.pumpAndSettle();
              await tester.runAsync(() async {
                final image = await boundary.toImage(pixelRatio: 1);
                try {
                  final bytes = await image.toByteData(
                    format: ui.ImageByteFormat.png,
                  );
                  const outputDir = String.fromEnvironment(
                    'CAPTURE_DIR',
                    defaultValue: 'artifacts/native-site-parity',
                  );
                  await File('$outputDir/search-$form.png')
                      .writeAsBytes(bytes!.buffer.asUint8List());
                } finally {
                  image.dispose();
                }
              });
              await tester.tap(find.byTooltip('关闭搜索'));
              await tester.pumpAndSettle();
              await done;
            }
            if (path == '/hub' && form == 'mobile') {
              for (final menu in ['探索', '账号菜单']) {
                await tester.tap(find.byTooltip(menu));
                await tester.pumpAndSettle();
                expect(find.byType(SiteMobileNavigation), findsOneWidget);
                expect(tester.takeException(), isNull);
                await tester.runAsync(() async {
                  final image = await boundary.toImage(pixelRatio: 1);
                  final bytes = await image.toByteData(
                    format: ui.ImageByteFormat.png,
                  );
                  const outputDir = String.fromEnvironment(
                    'CAPTURE_DIR',
                    defaultValue: 'artifacts/native-site-parity',
                  );
                  await File(
                    '$outputDir/${menu == '探索' ? 'explore' : 'account'}-mobile.png',
                  ).writeAsBytes(bytes!.buffer.asUint8List());
                  image.dispose();
                });
                await tester.tap(find.byTooltip('关闭导航'));
                await tester.pumpAndSettle();
              }
            }
            expect(tester.takeException(), isNull, reason: '$path ($form)');
          } finally {
            await tester.pumpWidget(const SizedBox.shrink());
            room.dispose();
          }
        }
      }
    },
    skip: !const bool.fromEnvironment('CAPTURE_UI'),
    timeout: const Timeout(Duration(minutes: 4)),
  );
}
