# 开源声明

## 本项目许可

XMtools 采用 [MIT License](LICENSE)。

## 第三方组件

项目通过 `pubspec.yaml` 引入 Flutter SDK 与多个开源 Dart/Flutter 包（cchess、shared_preferences、image_picker、path_provider、sqflite、file_picker、http、archive、collection、record、qr_flutter、qr、barcode、barcode_widget、zxing_lib、pointycastle、asn1lib、audioplayers、video_player 等），各包保留其原始许可，详见对应上游仓库。

`vendor/record_android/` 为 `record` 插件 Android 端 1.5.2 的本地兼容副本，沿用其 BSD 3-Clause 许可，见 [`vendor/record_android/LICENSE`](vendor/record_android/LICENSE)。

## 数据与接口

应用内部分功能读取公开接口，仅作展示与本地处理，不上传隐私数据：

- **每日新闻**：[60s API](https://60s.viki.moe) 公开简报接口。
- **AI 热点 / 精选资讯**：[AIHOT](https://aihot.news) 公开只读接口。
- **台风路径**：浙江省水利厅台风路径系统公开接口；底图为离线自绘示意图，非精确地图。
- **拍照水印气温**：[Open-Meteo](https://open-meteo.com) 公开天气接口（无需密钥）。
- **在线题库 / APK**：本项目 GitHub Releases 与公开对象存储；题库索引走 `xmhome.ljm123aaa.workers.dev`，失败回退公开 R2 域名。

用户自配的大模型接口仅由用户自行填写与授权，本项目不内置任何 API Key。

## 商标

GitHub、Flutter 及相关标识归各自所有者所有，本项目仅作功能集成与说明使用。
