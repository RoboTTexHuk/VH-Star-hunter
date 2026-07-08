import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as vegasdddMath;
import 'dart:ui';

import 'package:appsflyer_sdk/appsflyer_sdk.dart'
    show AppsFlyerOptions, AppsflyerSdk;
import 'package:device_info_plus/device_info_plus.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart'
    show MethodCall, MethodChannel, SystemUiOverlayStyle, SystemChrome;
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest.dart' as vegasdddTimezoneData;
import 'package:timezone/timezone.dart' as vegasdddTimezone;
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';

// Если эти классы есть в main.dart – оставь импорт.
import 'main.dart' show MafiaHarbor, CaptainHarbor, BillHarbor;

// ============================================================================
// NCUP инфраструктура (бывшая Dress Retro инфраструктура)
// ============================================================================

class VegasdddLogger {
  const VegasdddLogger();

  void vegasdddLogInfo(Object vegasdddMessage) =>
      debugPrint('[DressRetroLogger] $vegasdddMessage');

  void vegasdddLogWarn(Object vegasdddMessage) =>
      debugPrint('[DressRetroLogger/WARN] $vegasdddMessage');

  void vegasdddLogError(Object vegasdddMessage) =>
      debugPrint('[DressRetroLogger/ERR] $vegasdddMessage');
}

class VegasdddVault {
  static final VegasdddVault vegasdddSharedInstance =
  VegasdddVault._vegasdddInternalConstructor();
  VegasdddVault._vegasdddInternalConstructor();
  factory VegasdddVault() => vegasdddSharedInstance;

  final VegasdddLogger vegasdddLoggerInstance = const VegasdddLogger();
}

// ============================================================================
// Константы (статистика/кеш) — строки в кавычках не меняем
// ============================================================================

const String vegasdddLoadedOnceKey = 'wheel_loaded_once';
const String vegasdddStatEndpoint = 'https://getgame.portalroullete.bar/stat';
const String vegasdddCachedFcmKey = 'wheel_cached_fcm';

// НОВОЕ: ключи для сохранения SafeArea и цвета в SharedPreferences
const String vegasdddSafeAreaEnabledKey = 'safearea_enabled';
const String vegasdddSafeAreaColorKey = 'safearea_color';

// ---------------- Bank constants (из первого main.dart) ----------------

const Set<String> vegasdddBankSchemes = {
  'td',
  'rbc',
  'cibc',
  'scotiabank',
  'bmo',
  'bmodigitalbanking',
  'desjardins',
  'tangerine',
  'nationalbank',
  'simplii',
  'dominotoronto',
};

const Set<String> vegasdddBankDomains = {
  'td.com',
  'tdcanadatrust.com',
  'easyweb.td.com',
  'rbc.com',
  'royalbank.com',
  'online.royalbank.com',
  'cibc.com',
  'cibc.ca',
  'online.cibc.com',
  'scotiabank.com',
  'scotiaonline.scotiabank.com',
  'bmo.com',
  'bmo.ca',
  'bmodigitalbanking.com',
  'desjardins.com',
  'tangerine.ca',
  'nbc.ca',
  'nationalbank.ca',
  'simplii.com',
  'simplii.ca',
  'dominotoronto.com',
  'dominobank.com',
};

// ============================================================================
// Утилиты: VegasdddKit (бывший DressRetroKit)
// ============================================================================

class VegasdddKit {
  static bool vegasdddLooksLikeBareMail(Uri vegasdddUri) {
    final String vegasdddScheme = vegasdddUri.scheme;
    if (vegasdddScheme.isNotEmpty) return false;
    final String vegasdddRaw = vegasdddUri.toString();
    return vegasdddRaw.contains('@') && !vegasdddRaw.contains(' ');
  }

  static Uri vegasdddToMailto(Uri vegasdddUri) {
    final String vegasdddFull = vegasdddUri.toString();
    final List<String> vegasdddBits = vegasdddFull.split('?');
    final String vegasdddWho = vegasdddBits.first;
    final Map<String, String> vegasdddQuery =
    vegasdddBits.length > 1 ? Uri.splitQueryString(vegasdddBits[1]) : <String, String>{};
    return Uri(
      scheme: 'mailto',
      path: vegasdddWho,
      queryParameters: vegasdddQuery.isEmpty ? null : vegasdddQuery,
    );
  }

  static Uri vegasdddGmailize(Uri vegasdddMailUri) {
    final Map<String, String> vegasdddQp = vegasdddMailUri.queryParameters;
    final Map<String, String> vegasdddParams = <String, String>{
      'view': 'cm',
      'fs': '1',
      if (vegasdddMailUri.path.isNotEmpty) 'to': vegasdddMailUri.path,
      if ((vegasdddQp['subject'] ?? '').isNotEmpty) 'su': vegasdddQp['subject']!,
      if ((vegasdddQp['body'] ?? '').isNotEmpty) 'body': vegasdddQp['body']!,
      if ((vegasdddQp['cc'] ?? '').isNotEmpty) 'cc': vegasdddQp['cc']!,
      if ((vegasdddQp['bcc'] ?? '').isNotEmpty) 'bcc': vegasdddQp['bcc']!,
    };
    return Uri.https('mail.google.com', '/mail/', vegasdddParams);
  }

  static String vegasdddDigitsOnly(String vegasdddSource) =>
      vegasdddSource.replaceAll(RegExp(r'[^0-9+]'), '');
}

// ============================================================================
// Сервис открытия ссылок: VegasdddLinker (бывший DressRetroLinker)
// ============================================================================

class VegasdddLinker {
  static Future<bool> vegasdddOpen(Uri vegasdddUri) async {
    try {
      if (await launchUrl(
        vegasdddUri,
        mode: LaunchMode.inAppBrowserView,
      )) {
        return true;
      }
      return await launchUrl(
        vegasdddUri,
        mode: LaunchMode.externalApplication,
      );
    } catch (vegasdddError) {
      debugPrint('DressRetroLinker error: $vegasdddError; url=$vegasdddUri');
      try {
        return await launchUrl(
          vegasdddUri,
          mode: LaunchMode.externalApplication,
        );
      } catch (_) {
        return false;
      }
    }
  }
}

// ============================================================================
// Bank helpers (из первого main.dart)
// ============================================================================

bool vegasdddIsBankScheme(Uri vegasdddUri) {
  final String vegasdddScheme = vegasdddUri.scheme.toLowerCase();
  return vegasdddBankSchemes.contains(vegasdddScheme);
}

bool vegasdddIsBankDomain(Uri vegasdddUri) {
  final String vegasdddHost = vegasdddUri.host.toLowerCase();
  if (vegasdddHost.isEmpty) return false;

  for (final String vegasdddBank in vegasdddBankDomains) {
    final String vegasdddBankHost = vegasdddBank.toLowerCase();
    if (vegasdddHost == vegasdddBankHost || vegasdddHost.endsWith('.$vegasdddBankHost')) {
      return true;
    }
  }
  return false;
}

Future<bool> vegasdddOpenBank(Uri vegasdddUri) async {
  try {
    if (vegasdddIsBankScheme(vegasdddUri)) {
      final bool vegasdddOk = await launchUrl(
        vegasdddUri,
        mode: LaunchMode.externalApplication,
      );
      return vegasdddOk;
    }

    if ((vegasdddUri.scheme == 'http' || vegasdddUri.scheme == 'https') &&
        vegasdddIsBankDomain(vegasdddUri)) {
      final bool vegasdddOk = await launchUrl(
        vegasdddUri,
        mode: LaunchMode.externalApplication,
      );
      return vegasdddOk;
    }
  } catch (vegasdddE) {
    debugPrint('vegasdddOpenBank error: $vegasdddE; url=$vegasdddUri');
  }
  return false;
}

// ============================================================================
// FCM Background Handler
// ============================================================================

@pragma('vm:entry-point')
Future<void> vegasdddFcmBackgroundHandler(RemoteMessage vegasdddMessage) async {
  debugPrint("Spin ID: ${vegasdddMessage.messageId}");
  debugPrint("Spin Data: ${vegasdddMessage.data}");
}

// ============================================================================
// VegasdddDeviceProfile (бывший DressRetroDeviceProfile)
// ============================================================================

class VegasdddDeviceProfile {
  String? vegasdddDeviceId;
  String? vegasdddSessionId = 'wheel-one-off';
  String? vegasdddPlatformKind;
  String? vegasdddOsBuild;
  String? vegasdddAppVersion;
  String? vegasdddLocaleCode;
  String? vegasdddTimezoneName;
  bool vegasdddPushEnabled = true;

  // Новый UA из WebView
  String? vegasdddBaseUserAgent;

  // Для SafeArea
  bool vegasdddSafeAreaEnabled = false;
  String? vegasdddSafeAreaColor;

  Future<void> vegasdddInitialize() async {
    try {
      vegasdddTimezoneData.initializeTimeZones();
    } catch (_) {}

    final DeviceInfoPlugin vegasdddInfoPlugin = DeviceInfoPlugin();

    if (Platform.isAndroid) {
      final AndroidDeviceInfo vegasdddAndroidInfo =
      await vegasdddInfoPlugin.androidInfo;
      vegasdddDeviceId = vegasdddAndroidInfo.id;
      vegasdddPlatformKind = 'android';
      vegasdddOsBuild = vegasdddAndroidInfo.version.release;
    } else if (Platform.isIOS) {
      final IosDeviceInfo vegasdddIosInfo = await vegasdddInfoPlugin.iosInfo;
      vegasdddDeviceId = vegasdddIosInfo.identifierForVendor;
      vegasdddPlatformKind = 'ios';
      vegasdddOsBuild = vegasdddIosInfo.systemVersion;
    }

    final PackageInfo vegasdddPackageInfo = await PackageInfo.fromPlatform();
    vegasdddAppVersion = vegasdddPackageInfo.version;
    vegasdddLocaleCode = Platform.localeName.split('_').first;
    vegasdddTimezoneName = vegasdddTimezone.local.name;
    vegasdddSessionId = 'wheel-${DateTime.now().millisecondsSinceEpoch}';
  }

  Map<String, dynamic> vegasdddAsMap({String? vegasdddFcmToken}) => <String, dynamic>{
    'fcm_token': vegasdddFcmToken ?? 'missing_token',
    'device_id': vegasdddDeviceId ?? 'missing_id',
    'app_name': 'joiler',
    'instance_id': vegasdddSessionId ?? 'missing_session',
    'platform': vegasdddPlatformKind ?? 'missing_system',
    'os_version': vegasdddOsBuild ?? 'missing_build',
    'app_version': vegasdddAppVersion ?? 'missing_app',
    'language': vegasdddLocaleCode ?? 'en',
    'timezone': vegasdddTimezoneName ?? 'UTC',
    'push_enabled': vegasdddPushEnabled,
    'fthcashier': 'true',
    'safearea': vegasdddSafeAreaEnabled,
    'safearea_color': vegasdddSafeAreaColor ?? '',
    'base_ua': vegasdddBaseUserAgent ?? '',
  };
}

// ============================================================================
// AppsFlyer шпион: VegasdddSpy (бывший DressRetroSpy)
// ============================================================================

class VegasdddSpy {
  AppsFlyerOptions? vegasdddOptions;
  AppsflyerSdk? vegasdddSdk;

  String vegasdddAppsFlyerUid = '';
  String vegasdddAppsFlyerData = '';

  void vegasdddStart({VoidCallback? vegasdddOnUpdate}) {
    final AppsFlyerOptions vegasdddOpts = AppsFlyerOptions(
      afDevKey: 'qsBLmy7dAXDQhowM8V3ca4',
      appId: '6756072063',
      showDebug: true,
      timeToWaitForATTUserAuthorization: 0,
    );

    vegasdddOptions = vegasdddOpts;
    vegasdddSdk = AppsflyerSdk(vegasdddOpts);

    vegasdddSdk?.initSdk(
      registerConversionDataCallback: true,
      registerOnAppOpenAttributionCallback: true,
      registerOnDeepLinkingCallback: true,
    );

    vegasdddSdk?.startSDK(
      onSuccess: () => VegasdddVault()
          .vegasdddLoggerInstance
          .vegasdddLogInfo('WheelSpy started'),
      onError: (vegasdddCode, vegasdddMsg) => VegasdddVault()
          .vegasdddLoggerInstance
          .vegasdddLogError('WheelSpy error $vegasdddCode: $vegasdddMsg'),
    );

    vegasdddSdk?.onInstallConversionData((vegasdddValue) {
      vegasdddAppsFlyerData = vegasdddValue.toString();
      vegasdddOnUpdate?.call();
    });

    vegasdddSdk?.getAppsFlyerUID().then((vegasdddValue) {
      vegasdddAppsFlyerUid = vegasdddValue.toString();
      vegasdddOnUpdate?.call();
    });
  }
}

// ============================================================================
// Мост для FCM токена: VegasdddFcmBridge (бывший DressRetroFcmBridge)
// ============================================================================

class VegasdddFcmBridge {
  final VegasdddLogger vegasdddLog = const VegasdddLogger();
  String? vegasdddToken;
  final List<void Function(String)> vegasdddWaiters =
  <void Function(String)>[];

  String? get vegasdddCurrentToken => vegasdddToken;

  VegasdddFcmBridge() {
    const MethodChannel('com.example.fcm/token')
        .setMethodCallHandler((MethodCall vegasdddCall) async {
      if (vegasdddCall.method == 'setToken') {
        final String vegasdddTokenString = vegasdddCall.arguments as String;
        if (vegasdddTokenString.isNotEmpty) {
          vegasdddSetToken(vegasdddTokenString);
        }
      }
    });

    vegasdddRestoreToken();
  }

  Future<void> vegasdddRestoreToken() async {
    try {
      final SharedPreferences vegasdddPrefs =
      await SharedPreferences.getInstance();
      final String? vegasdddCached = vegasdddPrefs.getString(vegasdddCachedFcmKey);
      if (vegasdddCached != null && vegasdddCached.isNotEmpty) {
        vegasdddSetToken(vegasdddCached, vegasdddNotify: false);
      }
    } catch (_) {}
  }

  Future<void> vegasdddPersistToken(String vegasdddNewToken) async {
    try {
      final SharedPreferences vegasdddPrefs =
      await SharedPreferences.getInstance();
      await vegasdddPrefs.setString(vegasdddCachedFcmKey, vegasdddNewToken);
    } catch (_) {}
  }

  void vegasdddSetToken(
      String vegasdddNewToken, {
        bool vegasdddNotify = true,
      }) {
    vegasdddToken = vegasdddNewToken;
    vegasdddPersistToken(vegasdddNewToken);
    if (vegasdddNotify) {
      for (final void Function(String) vegasdddCallback
      in List<void Function(String)>.from(vegasdddWaiters)) {
        try {
          vegasdddCallback(vegasdddNewToken);
        } catch (vegasdddErr) {
          vegasdddLog.vegasdddLogWarn('fcm waiter error: $vegasdddErr');
        }
      }
      vegasdddWaiters.clear();
    }
  }

  Future<void> vegasdddWaitForToken(
      Function(String vegasdddTokenValue) vegasdddOnToken,
      ) async {
    try {
      await FirebaseMessaging.instance.requestPermission(
        alert: true,
        badge: true,
        sound: true,
      );

      if ((vegasdddToken ?? '').isNotEmpty) {
        vegasdddOnToken(vegasdddToken!);
        return;
      }

      vegasdddWaiters.add(vegasdddOnToken);
    } catch (vegasdddErr) {
      vegasdddLog.vegasdddLogError('wheelWaitToken error: $vegasdddErr');
    }
  }
}

// ============================================================================
// VegasdddLoader (новый лоадер)
// ============================================================================

class VegasdddLoader extends StatefulWidget {
  const VegasdddLoader({Key? key}) : super(key: key);

  @override
  State<VegasdddLoader> createState() => _VegasdddLoaderState();
}

class _VegasdddLoaderState extends State<VegasdddLoader>
    with SingleTickerProviderStateMixin {
  late AnimationController vegasdddController;

  static const Color vegasdddBackgroundColor = Color(0xFF05071B);

  @override
  void initState() {
    super.initState();
    SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
      statusBarColor: Colors.black,
      statusBarIconBrightness: Brightness.light,
      statusBarBrightness: Brightness.dark,
    ));
    vegasdddController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 3),
    )..repeat();
  }

  @override
  void dispose() {
    vegasdddController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      color: vegasdddBackgroundColor,
      child: AnimatedBuilder(
        animation: vegasdddController,
        builder: (BuildContext context, Widget? child) {
          final double vegasdddPhase =
              vegasdddController.value * 2 * vegasdddMath.pi;
          return CustomPaint(
            painter: VegasdddLoaderPainter(
              vegasdddPhase: vegasdddPhase,
            ),
            child: const SizedBox.expand(),
          );
        },
      ),
    );
  }
}

class VegasdddLoaderPainter extends CustomPainter {
  final double vegasdddPhase;

  VegasdddLoaderPainter({
    required this.vegasdddPhase,
  });

  @override
  void paint(Canvas vegasdddCanvas, Size vegasdddSize) {
    final double vegasdddWidth = vegasdddSize.width;
    final double vegasdddHeight = vegasdddSize.height;

    final Paint vegasdddBackgroundPaint = Paint()
      ..color = const Color(0xFF05071B)
      ..style = PaintingStyle.fill;
    vegasdddCanvas.drawRect(Offset.zero & vegasdddSize, vegasdddBackgroundPaint);

    final double vegasdddPulse = (vegasdddMath.sin(vegasdddPhase) + 1) / 2;

    final Paint vegasdddCirclePaint = Paint()
      ..style = PaintingStyle.fill
      ..shader = RadialGradient(
        colors: <Color>[
          Colors.red.withOpacity(0.14 + 0.16 * vegasdddPulse),
          Colors.transparent,
        ],
      ).createShader(
        Rect.fromCircle(
          center: Offset(vegasdddWidth * 0.5, vegasdddHeight * 0.45),
          radius: vegasdddHeight * (0.4 + 0.15 * vegasdddPulse),
        ),
      );

    vegasdddCanvas.drawCircle(
      Offset(vegasdddWidth * 0.5, vegasdddHeight * 0.45),
      vegasdddHeight * (0.4 + 0.15 * vegasdddPulse),
      vegasdddCirclePaint,
    );

    final Paint vegasdddOuterPaint = Paint()
      ..style = PaintingStyle.fill
      ..shader = RadialGradient(
        colors: <Color>[
          Colors.redAccent.withOpacity(0.10 + 0.10 * (1 - vegasdddPulse)),
          Colors.transparent,
        ],
      ).createShader(
        Rect.fromCircle(
          center: Offset(vegasdddWidth * 0.5, vegasdddHeight * 0.45),
          radius: vegasdddHeight * (0.55 + 0.10 * (1 - vegasdddPulse)),
        ),
      );
    vegasdddCanvas.drawCircle(
      Offset(vegasdddWidth * 0.5, vegasdddHeight * 0.45),
      vegasdddHeight * (0.55 + 0.10 * (1 - vegasdddPulse)),
      vegasdddOuterPaint,
    );

    final double vegasdddBaseSize = vegasdddWidth * 0.35;
    final double vegasdddFontSize =
        vegasdddBaseSize + vegasdddPulse * (vegasdddBaseSize * 0.15);

    const String vegasdddLetter = 'N';
    const String vegasdddWord = 'CUP';

    final TextPainter vegasdddLetterPainter = TextPainter(
      text: TextSpan(
        text: vegasdddLetter,
        style: TextStyle(
          fontSize: vegasdddFontSize,
          fontWeight: FontWeight.w900,
          color: Colors.red.shade600,
          letterSpacing: 4,
          shadows: <Shadow>[
            Shadow(
              color: Colors.redAccent.withOpacity(0.8),
              blurRadius: 22 + 18 * vegasdddPulse,
              offset: const Offset(0, 0),
            ),
            Shadow(
              color: Colors.black.withOpacity(0.8),
              blurRadius: 8,
              offset: const Offset(0, 4),
            ),
          ],
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: vegasdddWidth);

    final double vegasdddLetterX =
        (vegasdddWidth - vegasdddLetterPainter.width) / 2;
    final double vegasdddLetterY =
        (vegasdddHeight - vegasdddLetterPainter.height) / 2;

    final Offset vegasdddLetterOffset =
    Offset(vegasdddLetterX, vegasdddLetterY);

    final Rect vegasdddLetterRect = Rect.fromCenter(
      center: Offset(vegasdddWidth / 2, vegasdddHeight / 2),
      width: vegasdddLetterPainter.width * 1.4,
      height: vegasdddLetterPainter.height * 1.6,
    );

    final Paint vegasdddGlowPaint = Paint()
      ..maskFilter = MaskFilter.blur(
        BlurStyle.normal,
        28 + 24 * vegasdddPulse,
      )
      ..color = Colors.red.withOpacity(0.7 + 0.2 * vegasdddPulse);

    vegasdddCanvas.saveLayer(vegasdddLetterRect, vegasdddGlowPaint);
    vegasdddLetterPainter.paint(vegasdddCanvas, vegasdddLetterOffset);
    vegasdddCanvas.restore();

    vegasdddLetterPainter.paint(vegasdddCanvas, vegasdddLetterOffset);

    final double vegasdddCupFontSize = vegasdddWidth * 0.11;

    final TextPainter vegasdddCupPainterReal = TextPainter(
      text: TextSpan(
        text: vegasdddWord,
        style: TextStyle(
          fontSize: vegasdddCupFontSize,
          fontWeight: FontWeight.w600,
          color: Colors.red.shade100.withOpacity(0.95),
          letterSpacing: 5,
          shadows: <Shadow>[
            Shadow(
              color: Colors.redAccent.withOpacity(0.7),
              blurRadius: 12 + 10 * vegasdddPulse,
              offset: const Offset(0, 0),
            ),
          ],
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: vegasdddWidth);

    final double vegasdddCupX =
        (vegasdddWidth - vegasdddCupPainterReal.width) / 2;
    final double vegasdddCupY =
        vegasdddLetterY + vegasdddLetterPainter.height + vegasdddHeight * 0.03;

    final Offset vegasdddCupOffset = Offset(vegasdddCupX, vegasdddCupY);
    vegasdddCupPainterReal.paint(vegasdddCanvas, vegasdddCupOffset);
  }

  @override
  bool shouldRepaint(covariant VegasdddLoaderPainter vegasdddOldDelegate) =>
      vegasdddOldDelegate.vegasdddPhase != vegasdddPhase;
}

// ============================================================================
// Статистика (vegasdddFinalUrl / vegasdddPostStat) — строки не меняем
// ============================================================================

Future<String> vegasdddFinalUrl(
    String vegasdddStartUrl, {
      int vegasdddMaxHops = 10,
    }) async {
  final HttpClient vegasdddClient = HttpClient();

  try {
    Uri vegasdddCurrentUri = Uri.parse(vegasdddStartUrl);

    for (int vegasdddI = 0; vegasdddI < vegasdddMaxHops; vegasdddI++) {
      final HttpClientRequest vegasdddRequest =
      await vegasdddClient.getUrl(vegasdddCurrentUri);
      vegasdddRequest.followRedirects = false;
      final HttpClientResponse vegasdddResponse =
      await vegasdddRequest.close();

      if (vegasdddResponse.isRedirect) {
        final String? vegasdddLoc =
        vegasdddResponse.headers.value(HttpHeaders.locationHeader);
        if (vegasdddLoc == null || vegasdddLoc.isEmpty) break;

        final Uri vegasdddNextUri = Uri.parse(vegasdddLoc);
        vegasdddCurrentUri = vegasdddNextUri.hasScheme
            ? vegasdddNextUri
            : vegasdddCurrentUri.resolveUri(vegasdddNextUri);
        continue;
      }

      return vegasdddCurrentUri.toString();
    }

    return vegasdddCurrentUri.toString();
  } catch (vegasdddError) {
    debugPrint('wheelFinalUrl error: $vegasdddError');
    return vegasdddStartUrl;
  } finally {
    vegasdddClient.close(force: true);
  }
}

Future<void> vegasdddPostStat({
  required String vegasdddEvent,
  required int vegasdddTimeStart,
  required String vegasdddUrl,
  required int vegasdddTimeFinish,
  required String vegasdddAppSid,
  int? vegasdddFirstPageTs,
}) async {
  try {
    final String vegasdddResolvedUrl = await vegasdddFinalUrl(vegasdddUrl);
    final Map<String, dynamic> vegasdddPayload = <String, dynamic>{
      'event': vegasdddEvent,
      'timestart': vegasdddTimeStart,
      'timefinsh': vegasdddTimeFinish,
      'url': vegasdddResolvedUrl,
      'appleID': '6755681349',
      'open_count': '$vegasdddAppSid/$vegasdddTimeStart',
    };

    debugPrint('wheelStat $vegasdddPayload');

    final http.Response vegasdddResp = await http.post(
      Uri.parse('$vegasdddStatEndpoint/$vegasdddAppSid'),
      headers: <String, String>{
        'Content-Type': 'application/json',
      },
      body: jsonEncode(vegasdddPayload),
    );

    debugPrint(
        'wheelStat resp=${vegasdddResp.statusCode} body=${vegasdddResp.body}');
  } catch (vegasdddError) {
    debugPrint('wheelPostStat error: $vegasdddError');
  }
}

// ============================================================================
// WebView-экран: VegasdddTableView (бывший DressRetroTableView)
// SafeArea + SafeArea color + localStorage подхватываются из SharedPreferences
// ============================================================================

class VegasdddTableView extends StatefulWidget with WidgetsBindingObserver {
  String vegasdddStartingUrl;
  VegasdddTableView(this.vegasdddStartingUrl, {super.key});

  @override
  State<VegasdddTableView> createState() =>
      _VegasdddTableViewState(vegasdddStartingUrl);
}

class _VegasdddTableViewState extends State<VegasdddTableView>
    with WidgetsBindingObserver {
  _VegasdddTableViewState(this.vegasdddCurrentUrl);

  final VegasdddVault vegasdddVaultInstance = VegasdddVault();

  late InAppWebViewController vegasdddWebViewController;
  String? vegasdddPushToken;
  final VegasdddDeviceProfile vegasdddDeviceProfileInstance =
  VegasdddDeviceProfile();
  final VegasdddSpy vegasdddSpyInstance = VegasdddSpy();

  bool vegasdddOverlayBusy = false;
  String vegasdddCurrentUrl;
  DateTime? vegasdddLastPausedAt;

  bool vegasdddLoadedOnceSent = false;
  int? vegasdddFirstPageTimestamp;
  int vegasdddStartLoadTimestamp = 0;

  // --------- Социальные / внешние хосты / схемы ---------

  final Set<String> vegasdddExternalHosts = <String>{
    't.me',
    'telegram.me',
    'telegram.dog',
    'wa.me',
    'api.whatsapp.com',
    'chat.whatsapp.com',
    'bnl.com',
    'www.bnl.com',
    'facebook.com',
    'www.facebook.com',
    'm.facebook.com',
    'instagram.com',
    'www.instagram.com',
    'twitter.com',
    'www.twitter.com',
    'x.com',
    'www.x.com',
  };

  final Set<String> vegasdddExternalSchemes = <String>{
    'tg',
    'telegram',
    'whatsapp',
    'bnl',
    'fb-messenger',
    'sgnl',
    'tel',
    'mailto',
  };

  final Set<String> vegasdddSpecialSchemes = <String>{
    'tg',
    'telegram',
    'whatsapp',
    'viber',
    'skype',
    'fb-messenger',
    'sgnl',
    'tel',
    'mailto',
    'bnl',
  };

  // --------- UserAgent + SafeArea ---------

  String? _vegasdddBaseUserAgent;
  String _vegasdddCurrentUserAgent = '';
  String? _vegasdddServerUserAgent;
  bool _vegasdddIsInGoogleAuth = false;

  bool _vegasdddSafeAreaEnabled = false;
  Color _vegasdddSafeAreaBackgroundColor = Colors.black;

  // --------- POPUP (window.open) ---------

  InAppWebViewController? _vegasdddPopupWebViewController;
  bool _vegasdddIsPopupVisible = false;
  String? _vegasdddPopupUrl;
  CreateWindowAction? _vegasdddPopupCreateAction;
  bool _vegasdddPopupCanGoBack = false;
  String? _vegasdddPopupCurrentUrl;

  @override
  void initState() {
    super.initState();

    WidgetsBinding.instance.addObserver(this);
    FirebaseMessaging.onBackgroundMessage(vegasdddFcmBackgroundHandler);

    vegasdddFirstPageTimestamp = DateTime.now().millisecondsSinceEpoch;

    // 1) SafeArea state (enabled + color) подхватываем из SharedPreferences
    _vegasdddLoadSafeAreaFromPrefs();

    // 2) Push
    vegasdddInitPushAndGetToken();

    // 3) Профиль устройства -> localStorage + SharedPreferences (app_data)
    vegasdddDeviceProfileInstance.vegasdddInitialize().then((_) async {
      if (!mounted) return;
      await _vegasdddUpdateLocalStorage();
    });

    // 4) FCM + AppsFlyer
    vegasdddWireForegroundPushHandlers();
    vegasdddBindPlatformNotificationTap();
    vegasdddSpyInstance.vegasdddStart(vegasdddOnUpdate: () {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState vegasdddState) {
    if (vegasdddState == AppLifecycleState.paused) {
      vegasdddLastPausedAt = DateTime.now();
    }
    if (vegasdddState == AppLifecycleState.resumed) {
      if (Platform.isIOS && vegasdddLastPausedAt != null) {
        final DateTime vegasdddNow = DateTime.now();
        final Duration vegasdddDrift =
        vegasdddNow.difference(vegasdddLastPausedAt!);
        if (vegasdddDrift > const Duration(minutes: 25)) {
          vegasdddForceReloadToLobby();
        }
      }
      vegasdddLastPausedAt = null;
    }
  }

  void vegasdddForceReloadToLobby() {
    if (!mounted) return;
    WidgetsBinding.instance.addPostFrameCallback((Duration _) {
      if (!mounted) return;
      // здесь можно вернуть в MafiaHarbor/CaptainHarbor/BillHarbor при необходимости
    });
  }

  // --------------------------------------------------------------------------
  // Push / FCM
  // --------------------------------------------------------------------------

  void vegasdddWireForegroundPushHandlers() {
    FirebaseMessaging.onMessage.listen((RemoteMessage vegasdddMsg) {
      if (vegasdddMsg.data['uri'] != null) {
        vegasdddNavigateTo(vegasdddMsg.data['uri'].toString());
      } else {
        vegasdddReturnToCurrentUrl();
      }
    });

    FirebaseMessaging.onMessageOpenedApp.listen((RemoteMessage vegasdddMsg) {
      if (vegasdddMsg.data['uri'] != null) {
        vegasdddNavigateTo(vegasdddMsg.data['uri'].toString());
      } else {
        vegasdddReturnToCurrentUrl();
      }
    });
  }

  void vegasdddNavigateTo(String vegasdddNewUrl) async {
    await vegasdddWebViewController.loadUrl(
      urlRequest: URLRequest(url: WebUri(vegasdddNewUrl)),
    );
  }

  void vegasdddReturnToCurrentUrl() async {
    Future<void>.delayed(const Duration(seconds: 3), () {
      vegasdddWebViewController.loadUrl(
        urlRequest: URLRequest(url: WebUri(vegasdddCurrentUrl)),
      );
    });
  }

  Future<void> vegasdddInitPushAndGetToken() async {
    final FirebaseMessaging vegasdddFm = FirebaseMessaging.instance;
    await vegasdddFm.requestPermission(
      alert: true,
      badge: true,
      sound: true,
    );
    vegasdddPushToken = await vegasdddFm.getToken();
  }

  // --------------------------------------------------------------------------
  // Привязка канала: тап по уведомлению из native
  // --------------------------------------------------------------------------

  void vegasdddBindPlatformNotificationTap() {
    MethodChannel('com.example.fcm/notification')
        .setMethodCallHandler((MethodCall vegasdddCall) async {
      if (vegasdddCall.method == "onNotificationTap") {
        final Map<String, dynamic> vegasdddPayload =
        Map<String, dynamic>.from(vegasdddCall.arguments);
        debugPrint("URI from platform tap: ${vegasdddPayload['uri']}");
        final String? vegasdddUriString =
        vegasdddPayload["uri"]?.toString();
        if (vegasdddUriString != null &&
            !vegasdddUriString.contains("Нет URI")) {
          Navigator.pushAndRemoveUntil(
            context,
            MaterialPageRoute<Widget>(
              builder: (BuildContext vegasdddContext) =>
                  VegasdddTableView(vegasdddUriString),
            ),
                (Route<dynamic> vegasdddRoute) => false,
          );
        }
      }
    });
  }

  // --------------------------------------------------------------------------
  // localStorage + SharedPreferences: профиль устройства
  // --------------------------------------------------------------------------

  /// Обновляем app_data в localStorage И синхронно сохраняем JSON в SharedPreferences
  Future<void> _vegasdddUpdateLocalStorage() async {
    try {
      final Map<String, dynamic> vegasdddData =
      vegasdddDeviceProfileInstance.vegasdddAsMap(
          vegasdddFcmToken: vegasdddPushToken);

      final String vegasdddJson = jsonEncode(vegasdddData);

      // 1) В localStorage WebView
      await vegasdddWebViewController.evaluateJavascript(
        source:
        "localStorage.setItem('app_data', JSON.stringify($vegasdddJson));",
      );

      // 2) В SharedPreferences (чтобы при следующем запуске можно было восстановить)
      final SharedPreferences vegasdddPrefs =
      await SharedPreferences.getInstance();
      await vegasdddPrefs.setString('app_data', vegasdddJson);

      vegasdddVaultInstance.vegasdddLoggerInstance.vegasdddLogInfo(
          'app_data saved to localStorage & SharedPreferences: $vegasdddJson');
    } catch (vegasdddE, vegasdddSt) {
      vegasdddVaultInstance.vegasdddLoggerInstance.vegasdddLogError(
          'updateLocalStorage error: $vegasdddE\n$vegasdddSt');
    }
  }

  /// Восстанавливаем app_data из SharedPreferences обратно в localStorage
  Future<void> _vegasdddRestoreAppDataFromPrefsToLocalStorage() async {
    try {
      final SharedPreferences vegasdddPrefs =
      await SharedPreferences.getInstance();
      final String? vegasdddSavedJson = vegasdddPrefs.getString('app_data');
      if (vegasdddSavedJson == null || vegasdddSavedJson.isEmpty) {
        return;
      }

      final String vegasdddJs =
          "localStorage.setItem('app_data', JSON.stringify($vegasdddSavedJson));";

      await vegasdddWebViewController.evaluateJavascript(
          source: vegasdddJs);

      vegasdddVaultInstance.vegasdddLoggerInstance.vegasdddLogInfo(
          'app_data restored from SharedPreferences to localStorage: $vegasdddSavedJson');
    } catch (vegasdddE, vegasdddSt) {
      vegasdddVaultInstance.vegasdddLoggerInstance.vegasdddLogError(
          '_restoreAppDataFromPrefsToLocalStorage error: $vegasdddE\n$vegasdddSt');
    }
  }

  // --------------------------------------------------------------------------
  // UserAgent / SafeArea helpers
  // --------------------------------------------------------------------------

  bool _vegasdddIsGoogleUrl(Uri vegasdddUri) {
    final String vegasdddFull = vegasdddUri.toString().toLowerCase();
    return vegasdddFull.contains('google');
  }

  Future<void> _vegasdddApplyUserAgent({
    String? vegasdddFullUa,
    String? vegasdddUaTail,
  }) async {
    if (_vegasdddBaseUserAgent == null ||
        _vegasdddBaseUserAgent!.trim().isEmpty) {
      try {
        final vegasdddUa =
        await vegasdddWebViewController.evaluateJavascript(
          source: "navigator.userAgent",
        );
        if (vegasdddUa is String && vegasdddUa.trim().isNotEmpty) {
          _vegasdddBaseUserAgent = vegasdddUa.trim();
          _vegasdddCurrentUserAgent = _vegasdddBaseUserAgent!;
          vegasdddDeviceProfileInstance.vegasdddBaseUserAgent =
              _vegasdddBaseUserAgent;
          vegasdddVaultInstance.vegasdddLoggerInstance.vegasdddLogInfo(
              'Base User-Agent detected: $_vegasdddBaseUserAgent');
        }
      } catch (vegasdddE) {
        vegasdddVaultInstance.vegasdddLoggerInstance.vegasdddLogWarn(
            'Failed to get base userAgent from JS: $vegasdddE');
      }
    }

    if (_vegasdddBaseUserAgent == null ||
        _vegasdddBaseUserAgent!.trim().isEmpty) {
      vegasdddVaultInstance.vegasdddLoggerInstance.vegasdddLogWarn(
          'Base User-Agent is null, skip UA update');
      return;
    }

    String vegasdddNewUa;
    if (vegasdddFullUa != null && vegasdddFullUa.trim().isNotEmpty) {
      vegasdddNewUa = vegasdddFullUa.trim();
    } else if (vegasdddUaTail != null && vegasdddUaTail.trim().isNotEmpty) {
      vegasdddNewUa = "${_vegasdddBaseUserAgent!}/${vegasdddUaTail.trim()}";
    } else {
      vegasdddNewUa = _vegasdddBaseUserAgent!;
    }

    _vegasdddServerUserAgent = vegasdddNewUa;
    vegasdddVaultInstance.vegasdddLoggerInstance
        .vegasdddLogInfo('Server UA calculated: $_vegasdddServerUserAgent');
  }

  Future<void> _vegasdddUpdateUserAgentFromServerPayload(
      Map<dynamic, dynamic> vegasdddRoot) async {
    String? vegasdddFullUa;
    String? vegasdddUaTail;

    final dynamic vegasdddContent = vegasdddRoot['content'];
    if (vegasdddContent is Map) {
      if (vegasdddContent['fullua'] != null &&
          vegasdddContent['fullua'].toString().trim().isNotEmpty) {
        vegasdddFullUa = vegasdddContent['fullua'].toString().trim();
      }
      if (vegasdddContent['uatail'] != null &&
          vegasdddContent['uatail'].toString().trim().isNotEmpty) {
        vegasdddUaTail = vegasdddContent['uatail'].toString().trim();
      }
    }

    if (vegasdddFullUa == null &&
        vegasdddRoot['fullua'] != null &&
        vegasdddRoot['fullua'].toString().trim().isNotEmpty) {
      vegasdddFullUa = vegasdddRoot['fullua'].toString().trim();
    }
    if (vegasdddUaTail == null &&
        vegasdddRoot['uatail'] != null &&
        vegasdddRoot['uatail'].toString().trim().isNotEmpty) {
      vegasdddUaTail = vegasdddRoot['uatail'].toString().trim();
    }

    if (vegasdddUaTail == null) {
      final dynamic vegasdddAdata = vegasdddRoot['adata'];
      if (vegasdddAdata is Map &&
          vegasdddAdata['uatail'] != null &&
          vegasdddAdata['uatail'].toString().trim().isNotEmpty) {
        vegasdddUaTail = vegasdddAdata['uatail'].toString().trim();
      }
    }

    await _vegasdddApplyUserAgent(
      vegasdddFullUa: vegasdddFullUa,
      vegasdddUaTail: vegasdddUaTail,
    );
  }

  Future<void> _vegasdddApplyNormalUserAgentIfNeeded() async {
    if (_vegasdddIsInGoogleAuth) {
      vegasdddVaultInstance.vegasdddLoggerInstance.vegasdddLogInfo(
          'Skip normal UA apply because we are in Google auth');
      return;
    }

    final String vegasdddTargetUa =
        _vegasdddServerUserAgent ?? _vegasdddBaseUserAgent ?? 'random';

    if (vegasdddTargetUa == _vegasdddCurrentUserAgent) return;

    try {
      await vegasdddWebViewController.setSettings(
        settings: InAppWebViewSettings(userAgent: vegasdddTargetUa),
      );
      _vegasdddCurrentUserAgent = vegasdddTargetUa;
      debugPrint('[UA] NORMAL WEBVIEW USER AGENT: $_vegasdddCurrentUserAgent');
    } catch (vegasdddE) {
      vegasdddVaultInstance.vegasdddLoggerInstance.vegasdddLogError(
          'Error while setting UA "$vegasdddTargetUa": $vegasdddE');
    }
  }

  Future<void> _vegasdddAddRandomToUserAgentForGoogle() async {
    const String vegasdddTargetUa = 'random';
    if (_vegasdddCurrentUserAgent == vegasdddTargetUa &&
        _vegasdddIsInGoogleAuth) return;

    try {
      await vegasdddWebViewController.setSettings(
        settings: InAppWebViewSettings(userAgent: vegasdddTargetUa),
      );
      _vegasdddCurrentUserAgent = vegasdddTargetUa;
      _vegasdddIsInGoogleAuth = true;
      debugPrint('[UA] GOOGLE RANDOM USER AGENT: $_vegasdddCurrentUserAgent');
    } catch (vegasdddE) {
      vegasdddVaultInstance.vegasdddLoggerInstance.vegasdddLogError(
          'Error setting RANDOM UA for Google: $vegasdddE');
    }
  }

  Future<void> _vegasdddRestoreUserAgentAfterGoogleIfNeeded() async {
    if (!_vegasdddIsInGoogleAuth) return;
    _vegasdddIsInGoogleAuth = false;
    await _vegasdddApplyNormalUserAgentIfNeeded();
  }

  // Хелпер для парсинга HEX‑цвета (общий для SafeArea и prefs)
  Color _vegasdddParseHexColor(String vegasdddHex,
      {Color vegasdddFallback = const Color(0xFF1A1A22)}) {
    String vegasdddValue = vegasdddHex.trim();
    if (vegasdddValue.startsWith('#')) vegasdddValue = vegasdddValue.substring(1);
    if (vegasdddValue.length == 6) vegasdddValue = 'FF$vegasdddValue';
    final vegasdddIntColor = int.tryParse(vegasdddValue, radix: 16);
    if (vegasdddIntColor == null) return vegasdddFallback;
    return Color(vegasdddIntColor);
  }

  // НОВОЕ: загрузка SafeArea из SharedPreferences при старте
  Future<void> _vegasdddLoadSafeAreaFromPrefs() async {
    try {
      final SharedPreferences vegasdddPrefs =
      await SharedPreferences.getInstance();
      final bool vegasdddEnabled =
          vegasdddPrefs.getBool(vegasdddSafeAreaEnabledKey) ?? false;
      final String vegasdddColorHex =
          vegasdddPrefs.getString(vegasdddSafeAreaColorKey) ?? '';

      Color vegasdddBg = Colors.black;
      if (vegasdddEnabled) {
        if (vegasdddColorHex.isNotEmpty) {
          vegasdddBg = _vegasdddParseHexColor(
            vegasdddColorHex,
            vegasdddFallback: const Color(0xFF1A1A22),
          );
        } else {
          vegasdddBg = const Color(0xFF1A1A22);
        }
      }

      if (!mounted) return;

      setState(() {
        _vegasdddSafeAreaEnabled = vegasdddEnabled;
        _vegasdddSafeAreaBackgroundColor = vegasdddBg;
        vegasdddDeviceProfileInstance.vegasdddSafeAreaEnabled =
            vegasdddEnabled;
        vegasdddDeviceProfileInstance.vegasdddSafeAreaColor =
        vegasdddEnabled
            ? (vegasdddColorHex.isNotEmpty
            ? vegasdddColorHex
            : '#1A1A22')
            : '';
      });

      vegasdddVaultInstance.vegasdddLoggerInstance.vegasdddLogInfo(
          'SafeArea loaded from prefs: enabled=$vegasdddEnabled, color="$vegasdddColorHex"');
    } catch (vegasdddE, vegasdddSt) {
      vegasdddVaultInstance.vegasdddLoggerInstance.vegasdddLogError(
          '_loadSafeAreaFromPrefs error: $vegasdddE\n$vegasdddSt');
    }
  }

  void _vegasdddUpdateSafeAreaFromServerPayload(
      Map<dynamic, dynamic> vegasdddRoot) {
    bool? vegasdddSafearea;
    String? vegasdddBgLightHex;
    String? vegasdddBgDarkHex;

    final dynamic vegasdddContent = vegasdddRoot['content'];
    if (vegasdddContent is Map) {
      if (vegasdddContent['safearea'] != null) {
        final dynamic vegasdddRaw = vegasdddContent['safearea'];
        if (vegasdddRaw is bool) {
          vegasdddSafearea = vegasdddRaw;
        } else if (vegasdddRaw is String) {
          final String vegasdddV = vegasdddRaw.toLowerCase().trim();
          if (vegasdddV == 'true' || vegasdddV == '1' || vegasdddV == 'yes') {
            vegasdddSafearea = true;
          }
          if (vegasdddV == 'false' ||
              vegasdddV == '0' ||
              vegasdddV == 'no') {
            vegasdddSafearea = false;
          }
        } else if (vegasdddRaw is num) {
          vegasdddSafearea = vegasdddRaw != 0;
        }
      }

      if (vegasdddContent['safearea_color'] != null &&
          vegasdddContent['safearea_color'].toString().trim().isNotEmpty) {
        vegasdddBgLightHex =
            vegasdddContent['safearea_color'].toString().trim();
        vegasdddBgDarkHex = vegasdddBgLightHex;
      }
    }

    final dynamic vegasdddAdata = vegasdddRoot['adata'];
    if (vegasdddAdata is Map) {
      if (vegasdddSafearea == null &&
          vegasdddAdata['safearea'] != null) {
        final dynamic vegasdddRaw = vegasdddAdata['safearea'];
        if (vegasdddRaw is bool) {
          vegasdddSafearea = vegasdddRaw;
        } else if (vegasdddRaw is String) {
          final String vegasdddV = vegasdddRaw.toLowerCase().trim();
          if (vegasdddV == 'true' ||
              vegasdddV == '1' ||
              vegasdddV == 'yes') vegasdddSafearea = true;
          if (vegasdddV == 'false' ||
              vegasdddV == '0' ||
              vegasdddV == 'no') vegasdddSafearea = false;
        } else if (vegasdddRaw is num) {
          vegasdddSafearea = vegasdddRaw != 0;
        }
      }

      if (vegasdddAdata['bgsareaw'] != null &&
          vegasdddAdata['bgsareaw'].toString().trim().isNotEmpty) {
        vegasdddBgLightHex =
            vegasdddAdata['bgsareaw'].toString().trim();
      }
      if (vegasdddAdata['bgsareab'] != null &&
          vegasdddAdata['bgsareab'].toString().trim().isNotEmpty) {
        vegasdddBgDarkHex =
            vegasdddAdata['bgsareab'].toString().trim();
      }
    }

    if (vegasdddSafearea == null &&
        vegasdddRoot['safearea'] != null) {
      final dynamic vegasdddRaw = vegasdddRoot['safearea'];
      if (vegasdddRaw is bool) {
        vegasdddSafearea = vegasdddRaw;
      } else if (vegasdddRaw is String) {
        final String vegasdddV = vegasdddRaw.toLowerCase().trim();
        if (vegasdddV == 'true' ||
            vegasdddV == '1' ||
            vegasdddV == 'yes') vegasdddSafearea = true;
        if (vegasdddV == 'false' ||
            vegasdddV == '0' ||
            vegasdddV == 'no') vegasdddSafearea = false;
      } else if (vegasdddRaw is num) {
        vegasdddSafearea = vegasdddRaw != 0;
      }
    }

    if (vegasdddSafearea == null) return;

    final Brightness vegasdddPlatformBrightness =
        WidgetsBinding.instance.platformDispatcher.platformBrightness;

    String? vegasdddChosenHex;
    if (vegasdddPlatformBrightness == Brightness.light) {
      vegasdddChosenHex = vegasdddBgLightHex ?? vegasdddBgDarkHex;
    } else {
      vegasdddChosenHex = vegasdddBgDarkHex ?? vegasdddBgLightHex;
    }

    Color vegasdddBackground =
    vegasdddSafearea ? const Color(0xFF1A1A22) : Colors.black;

    if (vegasdddSafearea &&
        vegasdddChosenHex != null &&
        vegasdddChosenHex.isNotEmpty) {
      vegasdddBackground = _vegasdddParseHexColor(
        vegasdddChosenHex,
        vegasdddFallback: const Color(0xFF1A1A22),
      );
    }

    setState(() {
      _vegasdddSafeAreaEnabled = vegasdddSafearea!;
      _vegasdddSafeAreaBackgroundColor = vegasdddBackground;
      vegasdddDeviceProfileInstance.vegasdddSafeAreaEnabled =
      vegasdddSafearea!;
      vegasdddDeviceProfileInstance.vegasdddSafeAreaColor =
      vegasdddSafearea! ? (vegasdddChosenHex ?? '#1A1A22') : '';
    });

    () async {
      try {
        final SharedPreferences vegasdddPrefs =
            await SharedPreferences.getInstance();
        await vegasdddPrefs.setBool(
            vegasdddSafeAreaEnabledKey, vegasdddSafearea!);
        await vegasdddPrefs.setString(
          vegasdddSafeAreaColorKey,
          vegasdddDeviceProfileInstance.vegasdddSafeAreaColor ?? '',
        );
        vegasdddVaultInstance.vegasdddLoggerInstance.vegasdddLogInfo(
          'SafeArea saved to prefs: enabled=$vegasdddSafearea, color="${vegasdddDeviceProfileInstance.vegasdddSafeAreaColor}"',
        );
      } catch (vegasdddE, vegasdddSt) {
        vegasdddVaultInstance.vegasdddLoggerInstance.vegasdddLogError(
            'Error saving SafeArea to prefs: $vegasdddE\n$vegasdddSt');
      }
    }();
  }

  // --------------------------------------------------------------------------
  // POPUP helpers
  // --------------------------------------------------------------------------

  InAppWebViewSettings _vegasdddPopupSettings() {
    return InAppWebViewSettings(
      javaScriptEnabled: true,
      disableDefaultErrorPage: true,
      mediaPlaybackRequiresUserGesture: false,
      allowsInlineMediaPlayback: true,
      allowsPictureInPictureMediaPlayback: true,
      useOnDownloadStart: true,
      javaScriptCanOpenWindowsAutomatically: true,
      useShouldOverrideUrlLoading: true,
      supportMultipleWindows: true,
      transparentBackground: false,
      thirdPartyCookiesEnabled: true,
      sharedCookiesEnabled: true,
      domStorageEnabled: true,
      databaseEnabled: true,
      cacheEnabled: true,
      mixedContentMode: MixedContentMode.MIXED_CONTENT_ALWAYS_ALLOW,
      allowsBackForwardNavigationGestures: true,
    );
  }

  void _vegasdddOpenPopup(CreateWindowAction vegasdddReq,
      {String? vegasdddUrlString}) {
    setState(() {
      _vegasdddPopupCreateAction = vegasdddReq;
      _vegasdddPopupUrl = (vegasdddUrlString != null &&
          vegasdddUrlString.isNotEmpty)
          ? vegasdddUrlString
          : vegasdddReq.request.url?.toString();
      _vegasdddPopupCurrentUrl = _vegasdddPopupUrl;
      _vegasdddIsPopupVisible = true;
      _vegasdddPopupCanGoBack = false;
    });
  }

  void _vegasdddClosePopup() {
    setState(() {
      _vegasdddIsPopupVisible = false;
      _vegasdddPopupUrl = null;
      _vegasdddPopupCurrentUrl = null;
      _vegasdddPopupCreateAction = null;
      _vegasdddPopupCanGoBack = false;
      _vegasdddPopupWebViewController = null;
    });
  }

  Future<void> _vegasdddRefreshPopupCanGoBack() async {
    final InAppWebViewController? vegasdddC =
        _vegasdddPopupWebViewController;
    if (vegasdddC == null) {
      if (_vegasdddPopupCanGoBack && mounted) {
        setState(() {
          _vegasdddPopupCanGoBack = false;
        });
      }
      return;
    }
    try {
      final bool vegasdddCan = await vegasdddC.canGoBack();
      if (!mounted) return;
      if (vegasdddCan != _vegasdddPopupCanGoBack) {
        setState(() {
          _vegasdddPopupCanGoBack = vegasdddCan;
        });
      }
    } catch (_) {}
  }

  Future<void> _vegasdddHandlePopupBackPressed() async {
    final InAppWebViewController? vegasdddC =
        _vegasdddPopupWebViewController;
    if (vegasdddC == null) {
      _vegasdddClosePopup();
      return;
    }
    try {
      if (await vegasdddC.canGoBack()) {
        await vegasdddC.goBack();
        Future<void>.delayed(const Duration(milliseconds: 200), () {
          _vegasdddRefreshPopupCanGoBack();
        });
      } else {
        _vegasdddClosePopup();
      }
    } catch (_) {
      _vegasdddClosePopup();
    }
  }

  Widget _vegasdddBuildPopupOverlay() {
    if (!_vegasdddIsPopupVisible ||
        (_vegasdddPopupUrl == null && _vegasdddPopupCreateAction == null)) {
      return const SizedBox.shrink();
    }

    return Positioned.fill(
      child: Container(
        color: Colors.black.withOpacity(0.96),
        child: Column(
          children: [
            SafeArea(
              bottom: false,
              child: Container(
                color: Colors.black,
                height: 48,
                child: Row(
                  children: [
                    if (_vegasdddPopupCanGoBack)
                      IconButton(
                        icon:
                        const Icon(Icons.arrow_back, color: Colors.white),
                        onPressed: _vegasdddHandlePopupBackPressed,
                      )
                    else
                      IconButton(
                        icon: const Icon(Icons.close, color: Colors.white),
                        onPressed: _vegasdddClosePopup,
                      ),
                    const SizedBox(width: 8),
                  ],
                ),
              ),
            ),
            const Divider(height: 1, color: Colors.white24),
            Expanded(
              child: InAppWebView(
                windowId: _vegasdddPopupCreateAction?.windowId,
                initialUrlRequest: (_vegasdddPopupCreateAction?.windowId ==
                    null &&
                    _vegasdddPopupUrl != null)
                    ? URLRequest(url: WebUri(_vegasdddPopupUrl!))
                    : null,
                initialSettings: _vegasdddPopupSettings(),
                onWebViewCreated:
                    (InAppWebViewController vegasdddController) async {
                  _vegasdddPopupWebViewController = vegasdddController;
                },
                onLoadStart: (vegasdddController, vegasdddUri) async {
                  if (vegasdddUri != null) {
                    setState(() {
                      _vegasdddPopupCurrentUrl = vegasdddUri.toString();
                    });
                  }
                  await _vegasdddRefreshPopupCanGoBack();
                },
                onPermissionRequest: (vegasdddController, vegasdddRequest) async {
                  return PermissionResponse(
                    resources: vegasdddRequest.resources,
                    action: PermissionResponseAction.GRANT,
                  );
                },
                onLoadStop: (vegasdddController, vegasdddUri) async {
                  if (vegasdddUri != null) {
                    setState(() {
                      _vegasdddPopupCurrentUrl = vegasdddUri.toString();
                    });
                  }
                  await _vegasdddRefreshPopupCanGoBack();
                },
                onUpdateVisitedHistory:
                    (vegasdddController, vegasdddUrl, vegasdddIsReload) async {
                  if (vegasdddUrl != null) {
                    setState(() {
                      _vegasdddPopupCurrentUrl = vegasdddUrl.toString();
                    });
                  }
                  await _vegasdddRefreshPopupCanGoBack();
                },
                shouldOverrideUrlLoading:
                    (InAppWebViewController vegasdddController,
                    NavigationAction vegasdddNav) async {
                  final Uri? vegasdddUri = vegasdddNav.request.url;
                  if (vegasdddUri == null) {
                    return NavigationActionPolicy.ALLOW;
                  }

                  final String vegasdddScheme =
                  vegasdddUri.scheme.toLowerCase();

                  if (VegasdddKit.vegasdddLooksLikeBareMail(vegasdddUri)) {
                    final Uri vegasdddMailto =
                    VegasdddKit.vegasdddToMailto(vegasdddUri);
                    await VegasdddLinker.vegasdddOpen(
                        VegasdddKit.vegasdddGmailize(vegasdddMailto));
                    return NavigationActionPolicy.CANCEL;
                  }

                  if (vegasdddScheme == 'mailto') {
                    await VegasdddLinker.vegasdddOpen(
                        VegasdddKit.vegasdddGmailize(vegasdddUri));
                    return NavigationActionPolicy.CANCEL;
                  }

                  if (vegasdddScheme == 'tel') {
                    await launchUrl(
                      vegasdddUri,
                      mode: LaunchMode.externalApplication,
                    );
                    return NavigationActionPolicy.CANCEL;
                  }

                  if (vegasdddIsBankScheme(vegasdddUri) ||
                      ((vegasdddScheme == 'http' ||
                          vegasdddScheme == 'https') &&
                          vegasdddIsBankDomain(vegasdddUri))) {
                    await vegasdddOpenBank(vegasdddUri);
                    return NavigationActionPolicy.CANCEL;
                  }

                  if (vegasdddScheme != 'http' &&
                      vegasdddScheme != 'https') {
                    return NavigationActionPolicy.CANCEL;
                  }

                  return NavigationActionPolicy.ALLOW;
                },
                onCloseWindow: (vegasdddController) {
                  _vegasdddClosePopup();
                },
                onDownloadStartRequest:
                    (vegasdddController, vegasdddReq) async {
                  await VegasdddLinker.vegasdddOpen(vegasdddReq.url);
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  // --------------------------------------------------------------------------
  // UI
  // --------------------------------------------------------------------------

  @override
  Widget build(BuildContext vegasdddContext) {
    vegasdddBindPlatformNotificationTap();

    final bool vegasdddIsDark =
        MediaQuery.of(vegasdddContext).platformBrightness ==
            Brightness.dark;

    final Color vegasdddBgColor = _vegasdddSafeAreaEnabled
        ? _vegasdddSafeAreaBackgroundColor
        : (vegasdddIsDark ? Colors.black : Colors.white);

    final Widget vegasdddWebView = InAppWebView(
      initialSettings:  InAppWebViewSettings(
        javaScriptEnabled: true,
        disableDefaultErrorPage: true,
        mediaPlaybackRequiresUserGesture: false,
        allowsInlineMediaPlayback: true,
        allowsPictureInPictureMediaPlayback: true,
        useOnDownloadStart: true,
        javaScriptCanOpenWindowsAutomatically: true,
        useShouldOverrideUrlLoading: true,
        supportMultipleWindows: true,
      ),
      initialUrlRequest: URLRequest(
        url: WebUri(vegasdddCurrentUrl),
      ),
      onWebViewCreated: (InAppWebViewController vegasdddController) async {
        vegasdddWebViewController = vegasdddController;

        // Инициализация UA
        try {
          final vegasdddUa =
          await vegasdddController.evaluateJavascript(
            source: "navigator.userAgent",
          );
          if (vegasdddUa is String && vegasdddUa.trim().isNotEmpty) {
            _vegasdddBaseUserAgent = vegasdddUa.trim();
            _vegasdddCurrentUserAgent = _vegasdddBaseUserAgent!;
            vegasdddDeviceProfileInstance.vegasdddBaseUserAgent =
                _vegasdddBaseUserAgent;
            debugPrint('[UA] INITIAL: $_vegasdddBaseUserAgent');
          }
        } catch (vegasdddE) {
          vegasdddVaultInstance.vegasdddLoggerInstance.vegasdddLogWarn(
              'Failed to read navigator.userAgent: $vegasdddE');
        }

        await _vegasdddApplyNormalUserAgentIfNeeded();

        // После создания WebView — актуализируем localStorage
        await _vegasdddUpdateLocalStorage();

        // Через 6 секунд после открытия экрана — восстановление app_data из SharedPreferences
        Future<void>.delayed(const Duration(seconds: 6), () async {
          if (!mounted) return;
          await _vegasdddRestoreAppDataFromPrefsToLocalStorage();
        });

        vegasdddWebViewController.addJavaScriptHandler(
          handlerName: 'onServerResponse',
          callback: (List<dynamic> vegasdddArgs) {
            vegasdddVaultInstance.vegasdddLoggerInstance
                .vegasdddLogInfo("JS Args: $vegasdddArgs");

            try {
              dynamic vegasdddFirst =
              vegasdddArgs.isNotEmpty ? vegasdddArgs[0] : null;

              if (vegasdddFirst is List && vegasdddFirst.isNotEmpty) {
                vegasdddFirst = vegasdddFirst.first;
              }

              if (vegasdddFirst is Map) {
                final Map<dynamic, dynamic> vegasdddRoot =
                    vegasdddFirst;

                // safearea + userAgent из сервера
                _vegasdddUpdateSafeAreaFromServerPayload(vegasdddRoot);
                _vegasdddUpdateUserAgentFromServerPayload(vegasdddRoot);
                _vegasdddApplyNormalUserAgentIfNeeded();

                // При каждом ответе сервера можно обновлять localStorage
                _vegasdddUpdateLocalStorage();
              }

              try {
                return vegasdddArgs.reduce(
                        (dynamic vegasdddV, dynamic vegasdddE) =>
                    vegasdddV + vegasdddE);
              } catch (_) {
                return vegasdddArgs.toString();
              }
            } catch (vegasdddE) {
              return vegasdddArgs.toString();
            }
          },
        );
      },
      onLoadStart: (InAppWebViewController vegasdddController,
          Uri? vegasdddUri) async {
        vegasdddStartLoadTimestamp =
            DateTime.now().millisecondsSinceEpoch;

        if (vegasdddUri != null) {
          if (_vegasdddIsGoogleUrl(vegasdddUri)) {
            await _vegasdddAddRandomToUserAgentForGoogle();
          } else {
            await _vegasdddRestoreUserAgentAfterGoogleIfNeeded();
            await _vegasdddApplyNormalUserAgentIfNeeded();
          }

          if (VegasdddKit.vegasdddLooksLikeBareMail(vegasdddUri)) {
            try {
              await vegasdddController.stopLoading();
            } catch (_) {}
            final Uri vegasdddMailto =
            VegasdddKit.vegasdddToMailto(vegasdddUri);
            await VegasdddLinker.vegasdddOpen(
              VegasdddKit.vegasdddGmailize(vegasdddMailto),
            );
            return;
          }

          // банки
          if (vegasdddIsBankScheme(vegasdddUri) ||
              ((vegasdddUri.scheme == 'http' ||
                  vegasdddUri.scheme == 'https') &&
                  vegasdddIsBankDomain(vegasdddUri))) {
            try {
              await vegasdddController.stopLoading();
            } catch (_) {}
            await vegasdddOpenBank(vegasdddUri);
            return;
          }

          final String vegasdddScheme =
          vegasdddUri.scheme.toLowerCase();
          if (vegasdddScheme != 'http' && vegasdddScheme != 'https') {
            try {
              await vegasdddController.stopLoading();
            } catch (_) {}
          }
        }
      },
      onLoadStop: (InAppWebViewController vegasdddController,
          Uri? vegasdddUri) async {
        await vegasdddController.evaluateJavascript(
          source: "console.log('Hello from Roulette JS!');",
        );

        setState(() {
          vegasdddCurrentUrl =
              vegasdddUri?.toString() ?? vegasdddCurrentUrl;
        });

        await _vegasdddRestoreUserAgentAfterGoogleIfNeeded();
        await _vegasdddApplyNormalUserAgentIfNeeded();

        // После полной загрузки страницы обновляем localStorage
        await _vegasdddUpdateLocalStorage();

        // И сразу тянем app_data из SharedPreferences в localStorage
        await _vegasdddRestoreAppDataFromPrefsToLocalStorage();

        Future<void>.delayed(const Duration(seconds: 20), () {
          vegasdddSendLoadedOnce();
        });
      },
      shouldOverrideUrlLoading: (InAppWebViewController vegasdddController,
          NavigationAction vegasdddNav) async {
        final Uri? vegasdddUri = vegasdddNav.request.url;
        if (vegasdddUri == null) {
          return NavigationActionPolicy.ALLOW;
        }

        if (_vegasdddIsGoogleUrl(vegasdddUri)) {
          await _vegasdddAddRandomToUserAgentForGoogle();
        } else {
          await _vegasdddRestoreUserAgentAfterGoogleIfNeeded();
          await _vegasdddApplyNormalUserAgentIfNeeded();
        }

        if (VegasdddKit.vegasdddLooksLikeBareMail(vegasdddUri)) {
          final Uri vegasdddMailto =
          VegasdddKit.vegasdddToMailto(vegasdddUri);
          await VegasdddLinker.vegasdddOpen(
            VegasdddKit.vegasdddGmailize(vegasdddMailto),
          );
          return NavigationActionPolicy.CANCEL;
        }

        final String vegasdddScheme =
        vegasdddUri.scheme.toLowerCase();

        if (vegasdddScheme == 'mailto') {
          await VegasdddLinker.vegasdddOpen(
            VegasdddKit.vegasdddGmailize(vegasdddUri),
          );
          return NavigationActionPolicy.CANCEL;
        }

        if (vegasdddIsBankScheme(vegasdddUri) ||
            ((vegasdddScheme == 'http' || vegasdddScheme == 'https') &&
                vegasdddIsBankDomain(vegasdddUri))) {
          await vegasdddOpenBank(vegasdddUri);
          return NavigationActionPolicy.CANCEL;
        }

        if (vegasdddScheme == 'tel') {
          await launchUrl(
            vegasdddUri,
            mode: LaunchMode.externalApplication,
          );
          return NavigationActionPolicy.CANCEL;
        }

        final String vegasdddHost =
        vegasdddUri.host.toLowerCase();
        final bool vegasdddIsSocial = vegasdddHost.endsWith('facebook.com') ||
            vegasdddHost.endsWith('instagram.com') ||
            vegasdddHost.endsWith('twitter.com') ||
            vegasdddHost.endsWith('x.com');

        if (vegasdddIsSocial) {
          await VegasdddLinker.vegasdddOpen(vegasdddUri);
          return NavigationActionPolicy.CANCEL;
        }

        if (vegasdddIsExternalDestination(vegasdddUri)) {
          final Uri vegasdddMapped =
          vegasdddMapExternalToHttp(vegasdddUri);
          await VegasdddLinker.vegasdddOpen(vegasdddMapped);
          return NavigationActionPolicy.CANCEL;
        }

        if (vegasdddScheme != 'http' && vegasdddScheme != 'https') {
          return NavigationActionPolicy.CANCEL;
        }

        return NavigationActionPolicy.ALLOW;
      },
      onCreateWindow: (InAppWebViewController vegasdddController,
          CreateWindowAction vegasdddReq) async {
        final Uri? vegasdddUrl = vegasdddReq.request.url;
        if (vegasdddUrl == null) return false;

        if (_vegasdddIsGoogleUrl(vegasdddUrl)) {
          await _vegasdddAddRandomToUserAgentForGoogle();
        } else {
          await _vegasdddRestoreUserAgentAfterGoogleIfNeeded();
          await _vegasdddApplyNormalUserAgentIfNeeded();
        }

        if (VegasdddKit.vegasdddLooksLikeBareMail(vegasdddUrl)) {
          final Uri vegasdddMail =
          VegasdddKit.vegasdddToMailto(vegasdddUrl);
          await VegasdddLinker.vegasdddOpen(
            VegasdddKit.vegasdddGmailize(vegasdddMail),
          );
          return false;
        }

        final String vegasdddScheme =
        vegasdddUrl.scheme.toLowerCase();

        if (vegasdddScheme == 'mailto') {
          await VegasdddLinker.vegasdddOpen(
            VegasdddKit.vegasdddGmailize(vegasdddUrl),
          );
          return false;
        }

        if (vegasdddIsBankScheme(vegasdddUrl) ||
            ((vegasdddScheme == 'http' || vegasdddScheme == 'https') &&
                vegasdddIsBankDomain(vegasdddUrl))) {
          await vegasdddOpenBank(vegasdddUrl);
          return false;
        }

        if (vegasdddScheme == 'tel') {
          await launchUrl(
            vegasdddUrl,
            mode: LaunchMode.externalApplication,
          );
          return false;
        }

        final String vegasdddHost =
        vegasdddUrl.host.toLowerCase();
        final bool vegasdddIsSocial = vegasdddHost.endsWith('facebook.com') ||
            vegasdddHost.endsWith('instagram.com') ||
            vegasdddHost.endsWith('twitter.com') ||
            vegasdddHost.endsWith('x.com');

        if (vegasdddIsSocial) {
          await VegasdddLinker.vegasdddOpen(vegasdddUrl);
          return false;
        }

        if (vegasdddIsExternalDestination(vegasdddUrl)) {
          final Uri vegasdddMapped =
          vegasdddMapExternalToHttp(vegasdddUrl);
          await VegasdddLinker.vegasdddOpen(vegasdddMapped);
          return false;
        }

        // popup-логика: всё, что осталось http/https — открываем во всплывающем WebView
        if (vegasdddScheme == 'http' || vegasdddScheme == 'https') {
          _vegasdddOpenPopup(vegasdddReq,
              vegasdddUrlString: vegasdddUrl.toString());
          return true; // говорим WebView, что создаём окно сами
        }

        return false;
      },
    );

    final Widget vegasdddBody = Stack(
      children: <Widget>[
        vegasdddWebView,
        if (vegasdddOverlayBusy)
          const Positioned.fill(
            child: ColoredBox(
              color: Colors.black87,
              child: Center(
                child: CircularProgressIndicator(),
              ),
            ),
          ),
        _vegasdddBuildPopupOverlay(),
      ],
    );

    final Widget vegasdddWrapped =
    _vegasdddSafeAreaEnabled ? SafeArea(child: vegasdddBody) : vegasdddBody;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.light,
        statusBarBrightness: Brightness.dark,
      ),
      child: Scaffold(
        backgroundColor: vegasdddBgColor,
        body: vegasdddWrapped,
      ),
    );
  }

  // ========================================================================
  // Внешние “столы” (протоколы/мессенджеры/соцсети)
  // ========================================================================

  bool vegasdddIsExternalDestination(Uri vegasdddUri) {
    final String vegasdddScheme =
    vegasdddUri.scheme.toLowerCase();
    if (vegasdddExternalSchemes.contains(vegasdddScheme)) {
      return true;
    }

    if (vegasdddScheme == 'http' || vegasdddScheme == 'https') {
      final String vegasdddHost =
      vegasdddUri.host.toLowerCase();
      if (vegasdddExternalHosts.contains(vegasdddHost)) {
        return true;
      }
      if (vegasdddHost.endsWith('t.me')) return true;
      if (vegasdddHost.endsWith('wa.me')) return true;
      if (vegasdddHost.endsWith('m.me')) return true;
      if (vegasdddHost.endsWith('signal.me')) return true;
      if (vegasdddHost.endsWith('facebook.com')) return true;
      if (vegasdddHost.endsWith('instagram.com')) return true;
      if (vegasdddHost.endsWith('twitter.com')) return true;
      if (vegasdddHost.endsWith('x.com')) return true;
    }

    return false;
  }

  Uri vegasdddMapExternalToHttp(Uri vegasdddUri) {
    final String vegasdddScheme =
    vegasdddUri.scheme.toLowerCase();

    if (vegasdddScheme == 'tg' || vegasdddScheme == 'telegram') {
      final Map<String, String> vegasdddQp =
          vegasdddUri.queryParameters;
      final String? vegasdddDomain = vegasdddQp['domain'];
      if (vegasdddDomain != null && vegasdddDomain.isNotEmpty) {
        return Uri.https('t.me', '/$vegasdddDomain', <String, String>{
          if (vegasdddQp['start'] != null) 'start': vegasdddQp['start']!,
        });
      }
      final String vegasdddPath =
      vegasdddUri.path.isNotEmpty ? vegasdddUri.path : '';
      return Uri.https(
        't.me',
        '/$vegasdddPath',
        vegasdddUri.queryParameters.isEmpty
            ? null
            : vegasdddUri.queryParameters,
      );
    }

    if (vegasdddScheme == 'whatsapp') {
      final Map<String, String> vegasdddQp =
          vegasdddUri.queryParameters;
      final String? vegasdddPhone = vegasdddQp['phone'];
      final String? vegasdddText = vegasdddQp['text'];
      if (vegasdddPhone != null && vegasdddPhone.isNotEmpty) {
        return Uri.https(
          'wa.me',
          '/${VegasdddKit.vegasdddDigitsOnly(vegasdddPhone)}',
          <String, String>{
            if (vegasdddText != null && vegasdddText.isNotEmpty)
              'text': vegasdddText,
          },
        );
      }
      return Uri.https(
        'wa.me',
        '/',
        <String, String>{
          if (vegasdddText != null && vegasdddText.isNotEmpty)
            'text': vegasdddText,
        },
      );
    }

    if (vegasdddScheme == 'bnl') {
      final String vegasdddNewPath =
      vegasdddUri.path.isNotEmpty ? vegasdddUri.path : '';
      return Uri.https(
        'bnl.com',
        '/$vegasdddNewPath',
        vegasdddUri.queryParameters.isEmpty
            ? null
            : vegasdddUri.queryParameters,
      );
    }

    return vegasdddUri;
  }

  Future<void> vegasdddSendLoadedOnce() async {
    if (vegasdddLoadedOnceSent) {
      debugPrint('Wheel Loaded already sent, skip');
      return;
    }

    final int vegasdddNow =
        DateTime.now().millisecondsSinceEpoch;

    await vegasdddPostStat(
      vegasdddEvent: 'Loaded',
      vegasdddTimeStart: vegasdddStartLoadTimestamp,
      vegasdddTimeFinish: vegasdddNow,
      vegasdddUrl: vegasdddCurrentUrl,
      vegasdddAppSid: vegasdddSpyInstance.vegasdddAppsFlyerUid,
      vegasdddFirstPageTs: vegasdddFirstPageTimestamp,
    );

    vegasdddLoadedOnceSent = true;
  }
}