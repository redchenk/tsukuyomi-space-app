# 月读空间原生端与网站同步记录

本轮以网站主线 `d74c773b4c9ff4e27b3f2100d0e1272f6579dc45` 为参照，从 Flutter 主线 `8535d7d` 开始。发布版本为 `0.6.42+49`，应用更新标签为 `v0.6.42-beta.1`。Android 发布包使用仓库的持久发行密钥签名。

## 页面和交互

| 范围 | 已接入的行为 | 建议复查 |
| --- | --- | --- |
| 入口与导航 | 原生端启动进入八千代房间。水镜支持黄昏、夜景、暂停、全屏、探索与进入大厅。常规配色、跟随系统、元旦皮肤和开场按设置切换 | 冷启动、减少动态效果、手机键盘出现、底栏滚动隐藏和恢复、桌面快捷键 |
| 大厅与发现 | 12 位角色的肖像与名称、月下精选、站内搜索、创作菜单、页面目录、潮镜入口、关于和在线状态 | 同账号与访客可用入口、跳转参数、返回栈和随机场景 |
| 投稿与阅读 | 主舞台话题、搜索排序、分类和阅读归因。编辑器保留草稿、版本恢复、预览与附件。文章支持目录、图片查看、阅读样式、评论和互动 | 键盘操作、离开页面后的延迟回执、缩放与长文定位 |
| 社区和画廊 | 广场图文、聊天室、漂流瓶每日话题、画廊筛选和评论、图片上传编辑、附件库与管理、我的月读和公开主页 | 新消息标识、切换账号、拖入文件后先预览再确认、撤销点赞或收藏 |
| 百科与创作工具 | 人物与术语详情、漫游阅读、像素绘制、色板与模板、分享图、五子棋、练习和完整跑酷 | 桌面侧栏、窄屏棋盘、游戏失焦暂停与分开存档 |
| 房间与演出 | 每日欢迎、语音输入、房间设置、Live2D 灯光和排练、完整对话和日记、分享与导出、记忆处理状态及失败重试 | 服务端快照结束会话、保留迟到消息、回执丢失后重试、记录翻页时分数变化和退出登录 |
| 账号与管理 | 注册验证、登录二步验证、找回账号、成长任务、通知、支付和账号注销。管理端复用网站权限，支持审核、站内信预览与发送、元旦开关 | 角色权限、深链接确认、回执展示、会话过期、取消和错误恢复 |

网站路由表提取出 53 条路由，含别名的 55 个代表路径见 [路由快照](../test/fixtures/site_routes.json)。[路由测试](../test/site_routes_test.dart) 检查原生解析、别名、查询参数和锚点。路由可解析只说明入口能找到，业务写入和画面分别验证。

## 资源与可复现检查

在受信任的网站副本中按锁文件安装前端依赖。应用侧使用 Flutter 3.47.5、Node 24 和 Python，字体转换使用 fonttools 以及 Brotli。以下命令从原生仓库根目录运行。将 `SITE` 设为网站检出目录，使用独立副本可避免干扰日常开发。

```sh
export SITE=../tsukuyomi-space
node tool/ui/sync_site_routes.mjs "$SITE" --check
python3 tool/ui/sync_frontend.py "$SITE" --check
dart format --output=none --set-exit-if-changed lib test integration_test packages/tsukuyomi_live2d/lib packages/tsukuyomi_live2d/hook packages/tsukuyomi_studio_motion/lib
flutter analyze --no-pub
```

同步工具默认在临时目录构建字体、图标、插图、水镜、百科、角色、导览、多语言和路由数据，再和应用内文件逐个比较。需要更新时改用 `--write`，随后检查 Git 差异。同步输入包含网站可执行的 JavaScript，只应使用已核对的源代码。商用 SDK、模型和平台运行时遵循仓库的[构建说明](../README.md)及[第三方声明](../THIRD_PARTY_NOTICES.md)。

## 使用隔离站点验证

按仓库构建说明准备好 Live2D SDK 和角色模型后运行 `flutter pub get`。在第一个终端启动一次性 Express 站点，采用测试账号与独立数据库。测试只向本机站点写入。

```sh
PORT=4184 node tool/testing/site_room_fixture.cjs "$SITE"
```

在第二个终端运行以下检查。测试结束后停止刚才的本机站点。

```sh
RUN_SITE_FIXTURE=1 flutter test --no-pub --concurrency=1 \
  --dart-define=RUN_CUBISM_TESTS=true \
  --dart-define=RUN_WEBSITE_INTEGRATION=true \
  --dart-define=SITE_FIXTURE_ORIGIN=http://127.0.0.1:4184
```

[多语言界面测试](../test/site_ui_matrix_test.dart) 使用站点响应样本，检查宽度 360、390、768、1280、1920 下的中文、日文、英文和浅色、深色模式。英文场景放大到两倍字号。另有手机与桌面截图测试。系统字体和模拟器运行环境会影响结果。

```sh
flutter test --no-pub test/site_full_visual_capture_test.dart \
  --dart-define=CAPTURE_UI=true --dart-define=CAPTURE_DIR="$PWD/build/site-light"
flutter test --no-pub test/site_full_visual_capture_test.dart \
  --dart-define=CAPTURE_UI=true --dart-define=CAPTURE_DIR="$PWD/build/site-new-year" \
  --dart-define=CAPTURE_NEW_YEAR=true --dart-define=CAPTURE_THEME=dark
flutter test --no-pub test/room_visual_capture_test.dart \
  --dart-define=CAPTURE_UI=true --dart-define=RUN_CUBISM_TESTS=true \
  --dart-define=CAPTURE_DIR="$PWD/build/site-room"
```

## 验收边界

- 常规页面、路由、状态和操作由 Flutter 实现。水镜三维场景使用网站的本地 WebGL 资源，由平台 WebView 承载独立画布。无法创建画布时使用本地视频或静帧。Live2D 继续使用原生 Cubism。
- 网站从水镜进入，App 按网站的原生端说明直接进入房间。移动端保留安全区、键盘和原生分享行为。方向变化、字体栅格、图片选取、动态排序与动画采样时间会带来差异。房间优先让角色面部可见，游戏引导避开底栏。
- 本地网站联测使用原有后端与临时数据，外部存储、音乐与部分供应商行为由测试替身提供。模拟器验证覆盖指定路径和交互，不能代表全部真机、第三方登录、真实邮件、语音服务、支付到账或线上管理员写入。
- 网站专属的搜索引擎收录、网页预渲染、邮件投递、内容识别与基础设施由服务端承担。原生端按相同权限读取接口返回的内容和状态。
