import '../../core/models.dart';
import '../../core/site_client.dart';
import '../room/room_controller.dart';

/// A snapshot for requests that must never move to a different session.
/// Private lists, viewer flags, OTP and discussions never enter SiteRepository.
class EditionSession {
  EditionSession(this.controller)
    : site = controller.settings.siteUrl,
      owner = controller.scope,
      accountId = controller.account?.id,
      expired = controller.sessionExpired,
      revision = _revision(controller);
  final RoomController controller;
  final String site, owner;
  final String? accountId;
  final bool expired;
  final int? revision;
  static int? _revision(RoomController c) =>
      c.site is SiteClient ? (c.site as SiteClient).sessionRevision : null;

  bool get current =>
      site == controller.settings.siteUrl &&
      owner == controller.scope &&
      accountId == controller.account?.id &&
      expired == controller.sessionExpired &&
      revision == _revision(controller);
  Future<Map<String, dynamic>> request(
    String method,
    String path, [
    Map<String, dynamic>? body,
  ]) async {
    if (!current) throw const ApiFailure('登录状态已变化，请重试');
    final result = await (controller.site as SiteDataService).request(
      site,
      method,
      path,
      body,
    );
    if (!current) throw const ApiFailure('登录状态已变化，请重试');
    if (result['success'] == false) {
      throw ApiFailure(result['message']?.toString() ?? '操作失败，请稍后重试');
    }
    return result;
  }

  Future<dynamic> get(String path) async =>
      (await request('GET', path))['data'];
}
