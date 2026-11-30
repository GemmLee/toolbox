import 'package:flutter/material.dart';

import '../../../../core/settings/settings_controller.dart';
import '../../../../core/settings/tool_texts.dart';
import '../logic/quiz_remote_index.dart';

/// 「资源域名」弹窗：内置站点在当前网络不可达时，可换成能访问的镜像。
///
/// 输入框控制器由弹窗自己持有：关闭动画期间路由还在用这个控制器，
/// 在调用方 `await` 之后立刻 dispose 会触发「used after being disposed」。
Future<String?> showResourceBaseUrlDialog(BuildContext context) {
  return showDialog<String>(
    context: context,
    builder: (_) => const _ResourceBaseUrlDialog(),
  );
}

/// 应用弹窗返回的域名并返回新的索引服务；返回 null 表示用户放弃修改。
Future<QuizIndexService?> applyResourceBaseUrl(String? value) async {
  if (value == null) return null;
  await QuizIndexService.saveBaseUrlOverride(value);
  return QuizIndexService.defaultChain();
}

/// 资源域名输入框当前应显示的值：留空时提示默认站点。
String resourceBaseUrlHint() =>
    SettingsController.instance.quizResourceBaseUrl.trim().isEmpty
        ? QuizIndexService.kPagesResourceBaseUrl
        : SettingsController.instance.quizResourceBaseUrl;

class _ResourceBaseUrlDialog extends StatefulWidget {
  const _ResourceBaseUrlDialog();

  @override
  State<_ResourceBaseUrlDialog> createState() => _ResourceBaseUrlDialogState();
}

class _ResourceBaseUrlDialogState extends State<_ResourceBaseUrlDialog> {
  late final TextEditingController _controller =
      TextEditingController(text: resourceBaseUrlHint());

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(tr('资源域名')),
      content: TextField(
        controller: _controller,
        autofocus: true,
        keyboardType: TextInputType.url,
        decoration: const InputDecoration(hintText: 'https://...'),
        onSubmitted: (value) => Navigator.of(context).pop(value),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(tr('取消')),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(_controller.text),
          child: Text(tr('保存')),
        ),
      ],
    );
  }
}
