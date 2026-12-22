import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../core/app_scope.dart';
import '../../core/config.dart';
import '../../core/theme.dart';

/// Раздел веб-версии внутри приложения. Перед открытием ставим куки входа — второй раз
/// входить не нужно. Ссылки на другие сайты, звонки и почта открываются снаружи.
class WebScreen extends StatefulWidget {
  const WebScreen({super.key, required this.path, required this.title});

  final String path;
  final String title;

  static Future<void> open(BuildContext context, String path, String title) => Navigator.of(context)
      .push(MaterialPageRoute<void>(builder: (_) => WebScreen(path: path, title: title)));

  @override
  State<WebScreen> createState() => _WebScreenState();
}

class _WebScreenState extends State<WebScreen> {
  WebViewController? _controller;
  int _progress = 0;
  bool _failed = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_controller == null) _init();
  }

  Future<void> _init() async {
    final session = AppScope.of(context).session;
    await session.refresh();
    final web = Uri.parse(kWebUrl);
    final cookies = WebViewCookieManager();
    if (session.accessToken != null && session.accessCookieName != null) {
      await cookies.setCookie(WebViewCookie(
        name: session.accessCookieName!,
        value: session.accessToken!,
        domain: web.host,
        path: '/',
      ));
    }
    if (session.refreshToken != null && session.refreshCookieName != null) {
      await cookies.setCookie(WebViewCookie(
        name: session.refreshCookieName!,
        value: session.refreshToken!,
        domain: web.host,
        path: '/api/building/local/token/',
      ));
    }
    final controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(Brand.bg)
      ..setNavigationDelegate(NavigationDelegate(
        onProgress: (value) => mounted ? setState(() => _progress = value) : null,
        onPageStarted: (_) => mounted ? setState(() => _failed = false) : null,
        onWebResourceError: (error) {
          if (error.isForMainFrame == true && mounted) setState(() => _failed = true);
        },
        onNavigationRequest: (request) {
          final uri = Uri.tryParse(request.url);
          if (uri == null) return NavigationDecision.prevent;
          final sameSite = uri.host == web.host;
          if (!sameSite && uri.scheme != 'about' && uri.scheme != 'data' && uri.scheme != 'blob') {
            launchUrl(uri, mode: LaunchMode.externalApplication);
            return NavigationDecision.prevent;
          }
          return NavigationDecision.navigate;
        },
      ))
      ..loadRequest(Uri.parse('${kWebUrl.replaceAll(RegExp(r'/+$'), '')}${widget.path}'));
    if (mounted) setState(() => _controller = controller);
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        if (controller != null && await controller.canGoBack()) {
          await controller.goBack();
        } else if (context.mounted) {
          Navigator.of(context).pop();
        }
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(widget.title),
          actions: [
            IconButton(
              tooltip: 'Обновить',
              icon: const Icon(Icons.refresh),
              onPressed: controller?.reload,
            ),
          ],
          bottom: _progress < 100 && controller != null
              ? PreferredSize(
                  preferredSize: const Size.fromHeight(2),
                  child: LinearProgressIndicator(value: _progress / 100, minHeight: 2, color: Brand.action),
                )
              : null,
        ),
        body: controller == null
            ? const Center(child: CircularProgressIndicator(color: Brand.action))
            : _failed
                ? Center(
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      const Icon(Icons.cloud_off_outlined, size: 40, color: Brand.muted),
                      const SizedBox(height: 10),
                      const Text('Страница не открылась. Проверьте интернет.'),
                      const SizedBox(height: 14),
                      OutlinedButton(onPressed: controller.reload, child: const Text('Повторить')),
                    ]),
                  )
                : WebViewWidget(controller: controller),
      ),
    );
  }
}
