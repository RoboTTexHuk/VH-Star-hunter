import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'loaderVD.dart';


/// Полноэкранный WebView (flutter_inappwebview) без AppBar,
/// обёрнутый в SafeArea. Пока страница грузится — поверх
/// показывается LoaderScreen, после загрузки скрывается.
///
/// Использование:
/// ```dart
/// const WebViewScreen(
///   url: 'https://example.com',
///   backgroundAsset: 'assets/bgbg.png',
///   logoAsset: 'assets/logo.png',
/// )
/// ```
class WebViewScreen extends StatefulWidget {
  const WebViewScreen({
    super.key,
    required this.url,
    required this.backgroundAsset,
    required this.logoAsset,
  });

  /// Адрес, который откроется в WebView.
  final String url;

  /// Фон для лоадера.
  final String backgroundAsset;

  /// Лого для лоадера.
  final String logoAsset;

  @override
  State<WebViewScreen> createState() => _WebViewScreenState();
}

class _WebViewScreenState extends State<WebViewScreen> {
  InAppWebViewController? _webViewController;
  bool _isLoading = true;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      // Без AppBar
        backgroundColor: Colors.black,
      body: SafeArea(

        child: Stack(
          children: [
            InAppWebView(
              initialUrlRequest: URLRequest(url: WebUri(widget.url)),
              initialSettings: InAppWebViewSettings(
                javaScriptEnabled: true,
                mediaPlaybackRequiresUserGesture: false,
                allowsInlineMediaPlayback: true,
              ),
              onWebViewCreated: (controller) {
                _webViewController = controller;
              },
              onLoadStart: (controller, url) {
                if (!_isLoading) {
                  setState(() => _isLoading = true);
                }
              },
              onLoadStop: (controller, url) {
                setState(() => _isLoading = false);
              },
              onReceivedError: (controller, request, error) {
                setState(() => _isLoading = false);
              },
            ),

            // Лоадер поверх WebView, пока страница грузится
            if (_isLoading)
              Center(
                child: LoaderScreen(
                  backgroundAsset: widget.backgroundAsset,
                  logoAsset: widget.logoAsset,
                ),
              ),
          ],
        ),
      ),
    );
  }
}
