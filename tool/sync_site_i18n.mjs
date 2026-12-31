// Copy every original locale key into native data. Does not modify the website.
// Usage: node tool/sync_site_i18n.mjs ../tsukuyomi-space
import fs from 'node:fs';
import path from 'node:path';
import vm from 'node:vm';
import crypto from 'node:crypto';

const root = path.resolve(process.argv[2] || '../tsukuyomi-space');
const read = name => fs.readFileSync(path.join(root, 'src/frontend/i18n', name), 'utf8');
const strip = source => source.replace(/^import[^;]+;\s*/gm, '').replace(/export\s+(?=const)/g, '');
const { en } = vm.runInNewContext(`(function(){${strip(read('messages.en.js'))};return {en};})()`, {}, {timeout: 1000});
const { i18n } = vm.runInNewContext(`(function(){${strip(read('messages.js'))};return {i18n};})()`, {en}, {timeout: 1000});
const navigation = fs.readFileSync(path.join(root, 'src/frontend/services/siteNavigation.js'), 'utf8');
const navigationCopy = vm.runInNewContext(`(function(){${navigation.slice(0,navigation.indexOf('const aliases'))};return copy;})()`, {}, {timeout:1000});
const pet = fs.readFileSync(path.join(root, 'src/frontend/components/SitePet.vue'), 'utf8');
const petStart = pet.indexOf('const COPY ='), petEnd = pet.indexOf('\n\nconst frame',petStart);
const petData = vm.runInNewContext(`(function(){${pet.slice(petStart,petEnd)};return {COPY,GUIDES};})()`, {}, {timeout:1000});
function flatten(value, prefix = '', target = {}) {
  if (typeof value === 'string') target[prefix] = value;
  else for (const [key,item] of Object.entries(value)) flatten(item, prefix ? `${prefix}.${key}` : key, target);
  return target;
}
const extras = {};
const letters = vm.runInNewContext(strip(read('../data/driftCopy.js'))+';driftCopy', {}, {timeout:1000});
const interfaceCopy = JSON.parse(fs.readFileSync(path.join(root, 'src/frontend/i18n/interface-catalog.json'), 'utf8'));
const nativeCopy = JSON.parse(fs.readFileSync('tool/native_ui_copy.json','utf8'));
const roomStatus = JSON.parse(fs.readFileSync('tool/ui/room_status.json','utf8'));
const fields = (message) => (message.match(/\{\w+\}/g) ?? []).sort().join('|');
for (const [key, labels] of Object.entries(roomStatus)) {
  if (labels.length !== 3 || labels.some(value => !value?.trim() || fields(value) !== fields(labels[0]))) {
    throw new Error('Incomplete memory status translation ' + key);
  }
}
const nativeKeys = new Set();
for (const [zh,ja,en] of nativeCopy) {
  const text = zh.replaceAll('\\n','\n');
  if (nativeKeys.has(text)) throw new Error('Duplicate native label ' + zh);
  if (!ja?.trim() || !en?.trim()) throw new Error('Untranslated native label ' + zh);
  nativeKeys.add(text);
}
const growth = fs.readFileSync(path.join(root, 'src/frontend/pages/GrowthPage.vue'), 'utf8');
const growthCopy = growth.slice(growth.indexOf('const copy ='), growth.indexOf('const localizedLevelTitles ='));
const growthLevels = growth.slice(growth.indexOf('const localizedLevelTitles ='), growth.indexOf('const levelTitle ='));
const growthLabels = growth.slice(growth.indexOf('function taskText('), growth.indexOf('function setState('));
const taskKeys = ['checkin', 'daily_share', 'daily_article_engage', 'daily_stage_visit',
  'daily_article_publish', 'daily_plaza_engage', 'daily_pixel_engage', 'daily_gallery_upload',
  'daily_kaguya_run', 'daily_drift_prompt', 'daily_chatroom'];
const eventKeys = [...taskKeys, 'daily_chat', 'referral_joined', 'referral_invite',
  'article_view', 'article_like', 'article_bookmark', 'article_history'];
for (const language of ['zh','ja','en']) {
  const growthData = vm.runInNewContext(`(function(){
    ${growthCopy};${growthLevels};${growthLabels};
    return {
      copy, levels: localizedLevelTitles[props.lang],
      tasks: Object.fromEntries(taskKeys.map(key => [key, taskText({key})])),
      events: Object.fromEntries(eventKeys.map(key => [key, eventText({key})])),
    };
  })()`, {props:{lang:language}, computed:fn=>fn(), driftCopy: letters, taskKeys, eventKeys}, {timeout:1000});
  for (const [key, value] of [...Object.entries(growthData.tasks), ...Object.entries(growthData.events)]) {
    if (!value?.trim()) throw new Error(`Missing growth label ${language}.${key}`);
  }
  extras[language] = {
    ...flatten(navigationCopy[language], 'navigation'),
    ...flatten(petData.COPY[language], 'guide'),
    ...Object.fromEntries(petData.GUIDES.flatMap(item => item[language].map((value,index) => [`guide.pages.${item.key}.${index}`,value]))),
    ...flatten(letters[language],'drift'),
    ...Object.fromEntries(Object.entries(roomStatus).map(([key, values]) =>
      ['memoryStatus.' + key, values[['zh', 'ja', 'en'].indexOf(language)]])),
    ...flatten(growthData.copy, 'growth'),
    ...flatten(growthData.levels, 'growth.levels'),
    ...flatten(growthData.tasks, 'growth.tasks'),
    ...flatten(growthData.events, 'growth.events'),
  };
  for (const [source, locales] of Object.entries(interfaceCopy)) {
    const key = `sourceUi.${crypto.createHash('sha1').update(source).digest('hex').slice(0,12)}`;
    extras[language][key] = language === 'zh' ? source : (locales[language] || source);
  }
  extras[language]['growth.articleHint'] = {
    zh:'打开任意文章，点击点赞或收藏即可完成。',
    ja:'記事を開き、いいねか保存を押すと達成できます。',
    en:'Open any article, then click Like or Bookmark to complete.',
  }[language];
  for (const [zh,ja,en] of nativeCopy) {
    const key = `nativeUi.${crypto.createHash('sha1').update(zh).digest('hex').slice(0,12)}`;
    extras[language][key] = ({zh,ja,en})[language].replaceAll('\\n','\n');
  }
  extras[language].nativeMcpEndpoint = {zh:'MCP 端点',ja:'MCP エンドポイント',en:'MCP endpoint'}[language];
  extras[language].nativeGameRuntimeError = {zh:'游戏运行异常，请重开这一局',ja:'ゲームでエラーが発生しました。このゲームをやり直してください。',en:'The game encountered an error. Please restart this run.'}[language];
  extras[language].nativeMcpTransport = {zh:'MCP 连接方式',ja:'MCP 接続方式',en:'MCP transport'}[language];
  extras[language].nativeMcpRest = {zh:'REST 桥接',ja:'REST ブリッジ',en:'REST bridge'}[language];
  extras[language].nativeMcpHint = {zh:'支持 REST 桥接和 Streamable HTTP，自动完成 MCP 握手。搜索和当前图片理解按白名单调用；工具结果仅作为参考资料。',ja:'REST ブリッジと Streamable HTTP に対応し、MCP の接続処理を自動で行います。検索と添付画像の理解は許可リストに従います。ツールの結果は参考情報です。',en:'Supports REST bridges and Streamable HTTP with automatic MCP initialization. Search and current image understanding follow the allowlist; tool results are reference material.'}[language];
  extras[language].nativeEditorCharacters = {zh:'{count} 字符 · 草稿自动保存在当前站点与账号下',ja:'{count}文字 · 下書きは現在のサイトとアカウントに自動保存されます',en:'{count} characters · Drafts save automatically for this site and account'}[language];
  extras[language].nativeEditorPreviewSync = {zh:'预览与发布后的文章使用同一套排版。',ja:'プレビューと公開後の記事は同じ書式を使用します。',en:'The preview uses the same typography as the published article.'}[language];
  extras[language].nativeEditorPreviewEmpty = {zh:'写下内容，这里会显示文章效果。',ja:'本文を書くと、ここに記事のプレビューが表示されます。',en:'Start writing to see your article here.'}[language];
  extras[language].nativeAuthResendSeconds = {zh:'{count}s 后重发',ja:'{count}秒後に再送',en:'Resend in {count}s'}[language];
  extras[language].nativeLive2DAudienceQueue = {zh:'{count} 条留言等待回应',ja:'{count}件のメッセージが返答待ち',en:'{count} messages waiting for a response'}[language];
  extras[language].nativeLive2dLoading = {"zh": "正在载入 Live2D…", "ja": "Live2D を読み込み中…", "en": "Loading Live2D…"}[language];
  extras[language].nativeLive2dLoadFailed = {"zh": "Live2D 载入失败", "ja": "Live2D の読み込みに失敗", "en": "Live2D could not load"}[language];
  extras[language].nativeLive2dRetry = {"zh": "重试", "ja": "再試行", "en": "Try again"}[language];
  extras[language].nativeLive2dRenderer = {zh:'角色渲染方式',ja:'キャラクター描画',en:'Character renderer'}[language];
  extras[language].nativeLive2dRendererAuto = {zh:'原生 GPU（支持的平台优先，失败自动回退）',ja:'ネイティブ GPU（対応端末で優先、失敗時は互換描画）',en:'Native GPU (where supported, automatic fallback)'}[language];
  extras[language].nativeLive2dRendererCanvas = {zh:'兼容渲染（Flutter Canvas）',ja:'互換描画（Flutter Canvas）',en:'Compatibility (Flutter Canvas)'}[language];
  extras[language].nativeLive2dQuality = {zh:'角色画质',ja:'キャラクター画質',en:'Character quality'}[language];
  extras[language].nativeLive2dQualityAuto = {zh:'自动（推荐）',ja:'自動（推奨）',en:'Automatic (recommended)'}[language];
  extras[language].nativeLive2dQualityEconomy = {zh:'省电 · 降低显卡负载',ja:'省電力 · GPU 負荷を軽減',en:'Power saving · Lower GPU load'}[language];
  extras[language].nativeLive2dQualityFull = {zh:'细节优先',ja:'ディテール優先',en:'Detail priority'}[language];
  extras[language].nativeLive2dFrameRate = {zh:'角色帧率',ja:'キャラクターのフレームレート',en:'Character frame rate'}[language];
  extras[language].nativeLive2dFrameAuto = {zh:'自动（电脑 60 / 手机 30）',ja:'自動（PC 60 / モバイル 30）',en:'Automatic (desktop 60 / mobile 30)'}[language];
  extras[language].nativeLive2dPerformanceHint = {zh:'所有模式使用 2048 纹理。自动模式限制绘制开销；细节优先提高绘制预算，省电模式进一步降低负载。角色不跟随鼠标；隐藏页面、后台或最小化时暂停。',ja:'すべてのモードで 2048 テクスチャを使用します。自動モードは描画負荷を制限し、ディテール優先は描画予算を増やし、省電力は負荷をさらに軽減します。マウス追従は無効です。非表示、バックグラウンド、最小化時は停止します。',en:'All modes use 2048 textures. Automatic limits rendering cost; detail priority increases the drawing budget, while power saving reduces it further. Mouse tracking is disabled. Hidden pages, background apps and minimized windows pause the character.'}[language];
  extras[language].nativeProfileJoinedAt = {zh:'加入于 {date}',ja:'登録日 {date}',en:'Joined {date}'}[language];
  extras[language].nativeAssetPagination = {zh:'{total} 项 · 第 {page} / {pages} 页',ja:'{total}件 · {page} / {pages}ページ',en:'{total} items · Page {page} / {pages}'}[language];
}
const literal = value => JSON.stringify(value).replaceAll('$', '\\$');
let output = '// Generated by tool/sync_site_i18n.mjs. All keys from source messages.js/messages.en.js.\n';
output += 'const nativeSiteMessages = <String, Map<String, String>>{\n';
for (const language of ['zh', 'ja', 'en']) {
  const messages = i18n[language];
  if (!messages || Object.values(messages).some(value => typeof value !== 'string')) throw new Error(`Unsupported ${language} messages`);
  output += `  ${literal(language)}: {\n`;
  for (const [key,value] of Object.entries(messages)) output += `    ${literal(key)}: ${literal(value)},\n`;
  output += '  },\n';
}
output += '};\n';
output += 'const nativeSiteSupplementalMessages = <String, Map<String, String>>{\n';
for (const language of ['zh','ja','en']) {
  output += `  ${literal(language)}: {\n`;
  for (const [key,value] of Object.entries(extras[language])) output += `    ${literal(key)}: ${literal(value)},\n`;
  output += '  },\n';
}
output += '};\n';
fs.writeFileSync('lib/core/site_i18n_messages.dart', output);
console.log(Object.fromEntries(Object.entries(i18n).map(([lang,messages]) => [lang,Object.keys(messages).length])));
console.log('Navigation / guide keys:', Object.keys(extras.zh).length);
