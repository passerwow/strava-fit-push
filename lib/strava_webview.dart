import 'dart:collection';
import 'dart:convert';

import 'package:cross_file/cross_file.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

class StravaWebViewBridge extends ChangeNotifier {
  static final StravaWebViewBridge _instance = StravaWebViewBridge._internal();
  factory StravaWebViewBridge() => _instance;
  StravaWebViewBridge._internal();

  static final WebUri loginUrl = WebUri(
    'https://www.strava.com/athlete/training',
  );

  static const String _logoutScript = '''
    (() => {
      const logoutLink = document.createElement('a');
      logoutLink.rel = 'nofollow';
      logoutLink.dataset.method = 'delete';
      logoutLink.href = '/session';
      logoutLink.style.display = 'none';
      document.body.appendChild(logoutLink);
      logoutLink.click();
      logoutLink.remove();
      return true;
    })();
  ''';

  static const String _uploadScript = '''
    const csrfToken =
        document.querySelector('meta[name="csrf-token"]')?.content ?? '';
    if (!csrfToken) {
      throw new Error('CSRF token was not found on the current page');
    }

    const binary = atob(fileBase64);
    const bytes = Uint8Array.from(binary, (char) => char.charCodeAt(0));
    const formData = new FormData();
    formData.append('_method', 'post');
    formData.append('authenticity_token', csrfToken);
    formData.append(
      'files[]',
      new Blob([bytes], { type: 'application/octet-stream' }),
      fileName,
    );

    const response = await fetch('https://www.strava.com/upload/files', {
      method: 'POST',
      headers: {
        accept: 'text/plain, */*; q=0.01',
        'x-csrf-token': csrfToken,
        'x-requested-with': 'XMLHttpRequest',
      },
      body: formData,
      credentials: 'include',
    });

    return {
      ok: response.ok,
      status: response.status,
      body: await response.text(),
      pathname: location.pathname,
    };
  ''';

  InAppWebViewController? _controller;
  WebUri? _currentUrl;
  String _csrfToken = '';
  bool _isLoggedIn = false;

  WebUri? get currentUrl => _currentUrl;
  bool get isLoggedIn => _isLoggedIn;
  bool get isReady => _controller != null;

  void bindController(InAppWebViewController controller) {
    if (_controller == controller) return;
    _controller = controller;
    notifyListeners();
  }

  void unbindController(InAppWebViewController controller) {
    if (_controller != controller) return;
    _controller = null;
    _setSession(url: null, csrfToken: '', isLoggedIn: false, forceNotify: true);
  }

  void handleDomContentLoaded(WebUri? url, {required String csrfToken}) {
    _setSession(
      url: url,
      csrfToken: csrfToken,
      isLoggedIn: csrfToken.isNotEmpty,
    );
  }

  Future<void> logout() async {
    final controller = _requireController();
    await controller.evaluateJavascript(source: _logoutScript);
    _setSession(url: null, csrfToken: '', isLoggedIn: false);
  }

  Future<String> uploadStravaFile(XFile file) async {
    if (!isLoggedIn) {
      throw Exception('Please log in to Strava in the WebView first');
    }

    final controller = _requireController();
    final bytes = await file.readAsBytes();
    final result = await controller.callAsyncJavaScript(
      functionBody: _uploadScript,
      arguments: {'fileName': file.name, 'fileBase64': base64Encode(bytes)},
    );

    final value = result?.value;
    if (value is Map && value['ok'] == true) {
      final body = value['body']?.toString() ?? '';
      final status = value['status']?.toString() ?? '200';
      return 'WebView upload successful. Status: $status. $body';
    }
    throw Exception('WebView upload failed: $value');
  }

  InAppWebViewController _requireController() {
    final controller = _controller;
    if (controller == null) {
      throw Exception('Strava WebView is not ready');
    }
    return controller;
  }

  void _setSession({
    WebUri? url,
    required String csrfToken,
    required bool isLoggedIn,
    bool forceNotify = false,
  }) {
    final changed =
        forceNotify ||
        _currentUrl?.toString() != url?.toString() ||
        _csrfToken != csrfToken ||
        _isLoggedIn != isLoggedIn;

    _currentUrl = url;
    _csrfToken = csrfToken;
    _isLoggedIn = isLoggedIn;
    if (changed) notifyListeners();
  }
}

class StravaWebViewPage extends StatefulWidget {
  final VoidCallback? onReturnHome;

  const StravaWebViewPage({super.key, this.onReturnHome});

  @override
  State<StravaWebViewPage> createState() => _StravaWebViewPageState();
}

class _StravaWebViewPageState extends State<StravaWebViewPage> {
  static const String _handlerName = 'stravaDomContentLoadedUrl';

  static final UserScript _domScript = UserScript(
    source: '''
      (() => {
        if (window.self !== window.top) return;
        const notifyFlutter = () => {
          if (!window.flutter_inappwebview ||
              !window.flutter_inappwebview.callHandler) {
            window.addEventListener(
              'flutterInAppWebViewPlatformReady',
              notifyFlutter,
              { once: true }
            );
            return;
          }
          try {
            const csrfDOM = document.querySelector('meta[name="csrf-token"]');
            const csrfToken = (csrfDOM && csrfDOM.content) || '';
            window.flutter_inappwebview
              .callHandler('$_handlerName', {
                url: window.location.href,
                csrfToken
              })
              .catch(() => {});
          } catch (_) {}
        };
        if (document.readyState === 'loading') {
          document.addEventListener('DOMContentLoaded', notifyFlutter, { once: true });
        } else {
          notifyFlutter();
        }
      })();
    ''',
    injectionTime: UserScriptInjectionTime.AT_DOCUMENT_START,
    forMainFrameOnly: true,
  );

  final StravaWebViewBridge _bridge = StravaWebViewBridge();
  InAppWebViewController? _controller;

  void _handleDomContentLoaded(List<dynamic> arguments) {
    if (arguments.isEmpty) return;
    final payload = arguments.first;
    if (payload is! Map) return;
    final url = payload['url']?.toString();
    if (url == null || url.isEmpty) return;
    final csrfToken = payload['csrfToken']?.toString() ?? '';
    _bridge.handleDomContentLoaded(WebUri(url), csrfToken: csrfToken);
  }

  @override
  void dispose() {
    final controller = _controller;
    if (controller != null) {
      _bridge.unbindController(controller);
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('登录 Strava'),
        actions: [
          TextButton.icon(
            onPressed: widget.onReturnHome,
            icon: const Icon(Icons.keyboard_double_arrow_right_rounded),
            label: const Text('返回首页'),
          ),
        ],
      ),
      body: InAppWebView(
        initialUrlRequest: URLRequest(url: StravaWebViewBridge.loginUrl),
        initialUserScripts: UnmodifiableListView<UserScript>([_domScript]),
        initialSettings: InAppWebViewSettings(
          javaScriptEnabled: true,
          transparentBackground: false,
          allowsBackForwardNavigationGestures: true,
        ),
        onWebViewCreated: (controller) {
          _controller = controller;
          _bridge.bindController(controller);
          controller.addJavaScriptHandler(
            handlerName: _handlerName,
            callback: _handleDomContentLoaded,
          );
        },
      ),
    );
  }
}

class StravaWebViewShell extends StatefulWidget {
  final Widget child;

  const StravaWebViewShell({super.key, required this.child});

  static bool showWebView(BuildContext context) {
    final scope =
        context
                .getElementForInheritedWidgetOfExactType<
                  _StravaWebViewShellScope
                >()
                ?.widget
            as _StravaWebViewShellScope?;
    scope?.state.showWebView();
    return scope != null;
  }

  @override
  State<StravaWebViewShell> createState() => _StravaWebViewShellState();
}

class _StravaWebViewShellState extends State<StravaWebViewShell> {
  final StravaServiceNotifierBridge _modeSync = StravaServiceNotifierBridge();
  late final PageController _pageController = PageController(initialPage: 1);

  void Function()? _modeListener;

  @override
  void initState() {
    super.initState();
    _modeListener = () {
      if (!mounted) return;
      setState(() {});
      if (_modeSync.isWebViewMode()) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) showWebView();
        });
      }
    };
    _modeSync.bind(_modeListener!, _handleLoggedIn);
  }

  void _handleLoggedIn() {
    if (StravaWebViewBridge().isLoggedIn && _modeSync.isWebViewMode()) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _animateToPage(1));
    }
  }

  @override
  void dispose() {
    _modeSync.unbind(_modeListener!, _handleLoggedIn);
    _pageController.dispose();
    super.dispose();
  }

  void showWebView() {
    if (_modeSync.isWebViewMode()) _animateToPage(0);
  }

  void _showHome() {
    if (_modeSync.isWebViewMode()) _animateToPage(1);
  }

  void _animateToPage(int page) {
    if (!_pageController.hasClients) return;
    _pageController.animateToPage(
      page,
      duration: const Duration(milliseconds: 240),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!_modeSync.isWebViewMode()) return widget.child;

    return _StravaWebViewShellScope(
      state: this,
      child: PageView(
        controller: _pageController,
        physics: defaultTargetPlatform == TargetPlatform.android ||
                defaultTargetPlatform == TargetPlatform.iOS
            ? const NeverScrollableScrollPhysics()
            : null,
        allowImplicitScrolling: true,
        children: [
          StravaWebViewPage(onReturnHome: _showHome),
          widget.child,
        ],
      ),
    );
  }
}

/// Decoupled hook so [StravaWebViewShell] can react to [StravaService] changes
/// without circular file imports.
class StravaServiceNotifierBridge {
  static ChangeNotifier? serviceNotifier;
  static bool Function() isWebViewModeCheck = () => true;

  bool isWebViewMode() => isWebViewModeCheck();

  void bind(VoidCallback onModeChange, VoidCallback onBridgeChange) {
    serviceNotifier?.addListener(onModeChange);
    StravaWebViewBridge().addListener(onBridgeChange);
  }

  void unbind(VoidCallback onModeChange, VoidCallback onBridgeChange) {
    serviceNotifier?.removeListener(onModeChange);
    StravaWebViewBridge().removeListener(onBridgeChange);
  }
}

class _StravaWebViewShellScope extends InheritedWidget {
  final _StravaWebViewShellState state;

  const _StravaWebViewShellScope({required this.state, required super.child});

  @override
  bool updateShouldNotify(_StravaWebViewShellScope oldWidget) =>
      state != oldWidget.state;
}
