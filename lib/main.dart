import 'dart:async';
import 'dart:convert';
import 'dart:io'
    show Platform, HttpHeaders, HttpClient, HttpClientRequest, HttpClientResponse;

import 'package:appsflyer_sdk/appsflyer_sdk.dart' as appsflyer_core;
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart'
    show
    MethodChannel,
    SystemChrome,
    SystemUiOverlayStyle,
    MethodCall,
    VoidCallback;
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:http/http.dart' as http;

import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:timezone/data/latest.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz_zone;
import 'package:vegddd/pushvegas.dart';

import 'loadGame.dart';
import 'loaderVD.dart';

// ============================================================================
// Константы
// ============================================================================

const String vegasdddLoadedOnceKey = 'loaded_once';
const String vegasdddStatEndpoint = 'https://apisrc.vegddd.site/stat';
const String vegasdddCachedFcmKey = 'cached_fcm';
const String vegasdddCachedDeepKey = 'cached_deep_push_uri';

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
// OneLink / AppsFlyer домены — НЕ открывать во внешнем браузере
// ============================================================================

const Set<String> vegasdddOneLinkDomains = {
  'onelink.me',
  'app.appsflyer.com',
  'appsflyer.com',
  'af-link.com',
};

/// Проверяет, является ли URL ссылкой OneLink / AppsFlyer
bool vegasdddIsOneLinkUrl(Uri vegasdddUri) {
  final String vegasdddHost = vegasdddUri.host.toLowerCase();
  if (vegasdddHost.isEmpty) return false;

  for (final String vegasdddDomain in vegasdddOneLinkDomains) {
    final String vegasdddD = vegasdddDomain.toLowerCase();
    if (vegasdddHost == vegasdddD || vegasdddHost.endsWith('.$vegasdddD')) {
      return true;
    }
  }
  return false;
}

// ============================================================================
// Лёгкие сервисы
// ============================================================================

class VegasdddLoggerService {
  static final VegasdddLoggerService vegasdddSharedInstance =
  VegasdddLoggerService._vegasdddInternalConstructor();

  VegasdddLoggerService._vegasdddInternalConstructor();

  factory VegasdddLoggerService() => vegasdddSharedInstance;

  final Connectivity vegasdddConnectivity = Connectivity();

  void vegasdddLogInfo(Object vegasdddMessage) =>
      print('[I] $vegasdddMessage');
  void vegasdddLogWarn(Object vegasdddMessage) =>
      print('[W] $vegasdddMessage');
  void vegasdddLogError(Object vegasdddMessage) =>
      print('[E] $vegasdddMessage');
}

class VegasdddNetworkService {
  final VegasdddLoggerService vegasdddLogger = VegasdddLoggerService();

  Future<void> vegasdddPostJson(
      String vegasdddUrl,
      Map<String, dynamic> vegasdddData,
      ) async {
    try {
      await http.post(
        Uri.parse(vegasdddUrl),
        headers: <String, String>{'Content-Type': 'application/json'},
        body: jsonEncode(vegasdddData),
      );
    } catch (vegasdddError) {
      vegasdddLogger.vegasdddLogError('postJson error: $vegasdddError');
    }
  }
}

// ============================================================================
// Утилита: одновременное сохранение JSON в localStorage и SharedPreferences
// ============================================================================

Future<void> vegasdddSaveJsonToLocalStorageAndPrefs({
  required InAppWebViewController? vegasdddController,
  required String vegasdddKey,
  required Map<String, dynamic> vegasdddData,
}) async {
  final String vegasdddJsonString = jsonEncode(vegasdddData);

  if (vegasdddController != null) {
    try {
      await vegasdddController.evaluateJavascript(
        source:
        "localStorage.setItem('$vegasdddKey', JSON.stringify($vegasdddJsonString));",
      );
    } catch (vegasdddE, vegasdddSt) {
      VegasdddLoggerService().vegasdddLogError(
          'vegasdddSaveJsonToLocalStorageAndPrefs localStorage error: $vegasdddE\n$vegasdddSt');
    }
  }

  try {
    final SharedPreferences vegasdddPrefs =
    await SharedPreferences.getInstance();
    await vegasdddPrefs.setString(vegasdddKey, vegasdddJsonString);
  } catch (vegasdddE, vegasdddSt) {
    VegasdddLoggerService().vegasdddLogError(
        'vegasdddSaveJsonToLocalStorageAndPrefs prefs error: $vegasdddE\n$vegasdddSt');
  }
}

// ============================================================================
// Профиль устройства
// ============================================================================

class VegasdddDeviceProfile {
  String? vegasdddDeviceId;
  String? vegasdddSessionId = '';
  String? vegasdddPlatformName;
  String? vegasdddOsVersion;
  String? vegasdddAppVersion;
  String? vegasdddLanguageCode;
  String? vegasdddTimezoneName;
  bool vegasdddPushEnabled = false;

  bool vegasdddSafeAreaEnabled = false;
  String? vegasdddSafeAreaColor;

  bool vegasdddSafecasher = false;

  String? vegasdddBaseUserAgent;

  Map<String, dynamic>? vegasdddLastPushData;

  Map<String, dynamic>? vegasdddSavels;

  Future<void> vegasdddInitialize() async {
    final DeviceInfoPlugin vegasdddDeviceInfoPlugin = DeviceInfoPlugin();

    if (Platform.isAndroid) {
      final AndroidDeviceInfo vegasdddAndroidInfo =
      await vegasdddDeviceInfoPlugin.androidInfo;
      vegasdddDeviceId = vegasdddAndroidInfo.id;
      vegasdddPlatformName = 'android';
      vegasdddOsVersion = vegasdddAndroidInfo.version.release;
    } else if (Platform.isIOS) {
      final IosDeviceInfo vegasdddIosInfo =
      await vegasdddDeviceInfoPlugin.iosInfo;
      vegasdddDeviceId = vegasdddIosInfo.identifierForVendor;
      vegasdddPlatformName = 'ios';
      vegasdddOsVersion = vegasdddIosInfo.systemVersion;
    }

    final PackageInfo vegasdddPackageInfo =
    await PackageInfo.fromPlatform();
    vegasdddAppVersion = vegasdddPackageInfo.version;
    vegasdddLanguageCode = Platform.localeName.split('_').first;
    vegasdddTimezoneName = tz_zone.local.name;
    vegasdddSessionId =
    'test-${DateTime.now().millisecondsSinceEpoch}';
  }

  Map<String, dynamic> vegasdddToMap({String? fcmToken}) =>
      <String, dynamic>{
        'fcm_token': fcmToken ?? 'missing_token',
        'device_id': vegasdddDeviceId ?? 'missing_id',
        'app_name': 'vegddd',
        'instance_id': vegasdddSessionId ?? 'missing_session',
        'platform': vegasdddPlatformName ?? 'missing_system',
        'os_version': vegasdddOsVersion ?? 'missing_build',
        'app_version': '1.4.1' ?? 'missing_app',
        'language': vegasdddLanguageCode ?? 'en',
        'timezone': vegasdddTimezoneName ?? 'UTC',
        'push_enabled': vegasdddPushEnabled,
        'safe_area_native': vegasdddSafeAreaEnabled,
        'useragent': vegasdddBaseUserAgent ?? 'unknown_useragent',
        'savels': vegasdddSavels ?? <String, dynamic>{},
        'fpscashier': vegasdddSafecasher,
      };
}

// ============================================================================
// AppsFlyer Spy
// ============================================================================

class VegasdddAnalyticsSpyService {
  appsflyer_core.AppsFlyerOptions? vegasdddAppsFlyerOptions;
  appsflyer_core.AppsflyerSdk? vegasdddAppsFlyerSdk;

  String vegasdddAppsFlyerUid = '';
  String vegasdddAppsFlyerData = '';

  Map<String, dynamic>? vegasdddAppsFlyerOneLinkData;

  void vegasdddStartTracking({VoidCallback? vegasdddOnUpdate}) {
    final appsflyer_core.AppsFlyerOptions vegasdddConfig =
    appsflyer_core.AppsFlyerOptions(
      afDevKey: 'qsBLmy7dAXDQhowM8V3ca4',
      appId: '6788787398',
      showDebug: true,
      timeToWaitForATTUserAuthorization: 0,
    );

    vegasdddAppsFlyerOptions = vegasdddConfig;
    vegasdddAppsFlyerSdk = appsflyer_core.AppsflyerSdk(vegasdddConfig);

    vegasdddAppsFlyerSdk?.initSdk(
      registerConversionDataCallback: true,
      registerOnAppOpenAttributionCallback: true,
      registerOnDeepLinkingCallback: true,
    );

    vegasdddAppsFlyerSdk?.startSDK(
      onSuccess: () => VegasdddLoggerService()
          .vegasdddLogInfo('RetroCarAnalyticsSpy started'),
      onError: (int vegasdddCode, String vegasdddMsg) =>
          VegasdddLoggerService().vegasdddLogError(
              'RetroCarAnalyticsSpy error $vegasdddCode: $vegasdddMsg'),
    );

    vegasdddAppsFlyerSdk?.onInstallConversionData(
            (dynamic vegasdddValue) {
          vegasdddAppsFlyerData = vegasdddValue.toString();
          vegasdddOnUpdate?.call();
        });

    vegasdddAppsFlyerSdk?.getAppsFlyerUID().then((dynamic vegasdddValue) {
      vegasdddAppsFlyerUid = vegasdddValue.toString();
      vegasdddOnUpdate?.call();
    });
  }

  void vegasdddSetOneLinkData(Map<String, dynamic> vegasdddData) {
    vegasdddAppsFlyerOneLinkData = vegasdddData;
    VegasdddLoggerService().vegasdddLogInfo(
        'VegasdddAnalyticsSpyService: OneLink data updated: $vegasdddData');
  }
}

// ============================================================================
// FCM фон
// ============================================================================

@pragma('vm:entry-point')
Future<void> vegasdddFcmBackgroundHandler(RemoteMessage vegasdddMessage) async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp();

  VegasdddLoggerService()
      .vegasdddLogInfo('bg-fcm: ${vegasdddMessage.messageId}');
  VegasdddLoggerService()
      .vegasdddLogInfo('bg-data: ${vegasdddMessage.data}');

  final dynamic vegasdddLink = vegasdddMessage.data['uri'];
  if (vegasdddLink != null) {
    try {
      final SharedPreferences vegasdddPrefs =
      await SharedPreferences.getInstance();
      await vegasdddPrefs.setString(
        vegasdddCachedDeepKey,
        vegasdddLink.toString(),
      );
    } catch (vegasdddE) {
      VegasdddLoggerService()
          .vegasdddLogError('bg-fcm save deep failed: $vegasdddE');
    }
  }
}

// ============================================================================
// FCM Bridge — токен
// ============================================================================

class VegasdddFcmBridge {
  final VegasdddLoggerService vegasdddLogger = VegasdddLoggerService();

  static const MethodChannel _vegasdddTokenChannel =
  MethodChannel('com.example.fcm/token');

  String? vegasdddToken;
  final List<void Function(String)> vegasdddTokenWaiters =
  <void Function(String)>[];

  String? get vegasdddFcmToken => vegasdddToken;

  Timer? _vegasdddRequestTimer;
  int _vegasdddRequestAttempts = 0;
  final int _vegasdddMaxAttempts = 10;

  VegasdddFcmBridge() {
    _vegasdddTokenChannel
        .setMethodCallHandler((MethodCall vegasdddCall) async {
      if (vegasdddCall.method == 'setToken') {
        final String vegasdddTokenString =
        vegasdddCall.arguments as String;
        vegasdddLogger.vegasdddLogInfo(
            'VegasdddFcmBridge: got token from native channel = $vegasdddTokenString');
        if (vegasdddTokenString.isNotEmpty) {
          vegasdddSetToken(vegasdddTokenString);
        }
      }
    });

    vegasdddRestoreToken();
    _vegasdddRequestNativeToken();
    _vegasdddStartRequestTimer();
  }

  Future<void> _vegasdddRequestNativeToken() async {
    try {
      vegasdddLogger
          .vegasdddLogInfo('VegasdddFcmBridge: request native getToken()');
      final String? vegasdddTokenResult =
      await _vegasdddTokenChannel.invokeMethod<String>('getToken');
      if (vegasdddTokenResult != null && vegasdddTokenResult.isNotEmpty) {
        vegasdddLogger.vegasdddLogInfo(
            'VegasdddFcmBridge: native getToken() returns $vegasdddTokenResult');
        vegasdddSetToken(vegasdddTokenResult);
      } else {
        vegasdddLogger.vegasdddLogWarn(
            'VegasdddFcmBridge: native getToken() returned empty');
      }
    } catch (vegasdddE) {
      vegasdddLogger.vegasdddLogWarn(
          'VegasdddFcmBridge: getToken invoke error: $vegasdddE');
    }
  }

  void _vegasdddStartRequestTimer() {
    _vegasdddRequestTimer?.cancel();
    _vegasdddRequestAttempts = 0;

    _vegasdddRequestTimer =
        Timer.periodic(const Duration(seconds: 5), (Timer vegasdddT) async {
          if ((vegasdddToken ?? '').isNotEmpty) {
            vegasdddLogger.vegasdddLogInfo(
                'VegasdddFcmBridge: token already set, stop request timer');
            vegasdddT.cancel();
            return;
          }

          if (_vegasdddRequestAttempts >= _vegasdddMaxAttempts) {
            vegasdddLogger.vegasdddLogWarn(
                'VegasdddFcmBridge: max getToken attempts reached, stop timer');
            vegasdddT.cancel();
            return;
          }

          _vegasdddRequestAttempts++;
          vegasdddLogger.vegasdddLogInfo(
              'VegasdddFcmBridge: retry getToken() attempt #$_vegasdddRequestAttempts');
          await _vegasdddRequestNativeToken();
        });
  }

  Future<void> vegasdddRestoreToken() async {
    try {
      final SharedPreferences vegasdddPrefs =
      await SharedPreferences.getInstance();
      final String? vegasdddCachedToken =
      vegasdddPrefs.getString(vegasdddCachedFcmKey);
      if (vegasdddCachedToken != null && vegasdddCachedToken.isNotEmpty) {
        vegasdddLogger.vegasdddLogInfo(
            'VegasdddFcmBridge: restored cached token = $vegasdddCachedToken');
        vegasdddSetToken(vegasdddCachedToken, vegasdddNotify: false);
      }
    } catch (vegasdddE) {
      vegasdddLogger.vegasdddLogError('vegasdddRestoreToken error: $vegasdddE');
    }
  }

  Future<void> vegasdddPersistToken(String vegasdddNewToken) async {
    try {
      final SharedPreferences vegasdddPrefs =
      await SharedPreferences.getInstance();
      await vegasdddPrefs.setString(
          vegasdddCachedFcmKey, vegasdddNewToken);
    } catch (vegasdddE) {
      vegasdddLogger
          .vegasdddLogError('vegasdddPersistToken error: $vegasdddE');
    }
  }

  void vegasdddSetToken(
      String vegasdddNewToken, {
        bool vegasdddNotify = true,
      }) {
    vegasdddToken = vegasdddNewToken;
    vegasdddPersistToken(vegasdddNewToken);

    if (vegasdddNotify) {
      for (final void Function(String) vegasdddCallback
      in List<void Function(String)>.from(vegasdddTokenWaiters)) {
        try {
          vegasdddCallback(vegasdddNewToken);
        } catch (vegasdddError) {
          vegasdddLogger
              .vegasdddLogWarn('fcm waiter error: $vegasdddError');
        }
      }
      vegasdddTokenWaiters.clear();
    }
  }

  Future<void> vegasdddWaitForToken(
      Function(String vegasdddToken) vegasdddOnToken,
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

      vegasdddTokenWaiters.add(vegasdddOnToken);
    } catch (vegasdddError) {
      vegasdddLogger
          .vegasdddLogError('vegasdddWaitForToken error: $vegasdddError');
    }
  }

  void vegasdddDispose() {
    _vegasdddRequestTimer?.cancel();
  }
}

// ============================================================================
// Splash / Hall
// ============================================================================

class VegasdddHall extends StatefulWidget {
  const VegasdddHall({Key? vegasdddKey}) : super(key: vegasdddKey);

  @override
  State<VegasdddHall> createState() => _VegasdddHallState();
}

class _VegasdddHallState extends State<VegasdddHall> {
  final VegasdddFcmBridge vegasdddFcmBridgeInstance = VegasdddFcmBridge();
  bool vegasdddNavigatedOnce = false;
  Timer? vegasdddFallbackTimer;

  @override
  void initState() {
    super.initState();

    SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
      statusBarColor: Colors.black,
      statusBarIconBrightness: Brightness.light,
      statusBarBrightness: Brightness.dark,
    ));

    vegasdddFcmBridgeInstance.vegasdddWaitForToken(
            (String vegasdddToken) {
          vegasdddGoToHarbor(vegasdddToken);
        });

    vegasdddFallbackTimer = Timer(
      const Duration(seconds: 8),
          () => vegasdddGoToHarbor(''),
    );
  }

  void vegasdddGoToHarbor(String vegasdddSignal) {
    if (vegasdddNavigatedOnce) return;
    vegasdddNavigatedOnce = true;
    vegasdddFallbackTimer?.cancel();

    Navigator.pushReplacement(
      context,
      MaterialPageRoute<Widget>(
        builder: (BuildContext vegasdddContext) =>
            VegasdddHarbor(vegasdddSignal: vegasdddSignal),
      ),
    );
  }

  @override
  void dispose() {
    vegasdddFallbackTimer?.cancel();
    vegasdddFcmBridgeInstance.vegasdddDispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext vegasdddContext) {
    return const Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: Center(
          child: Center(child: LoaderScreen(
            backgroundAsset: 'assets/bgbg.png',
            logoAsset: 'assets/logo.png',
          ))
        ),
      ),
    );
  }
}

// ============================================================================
// ViewModel + Courier
// ============================================================================

class VegasdddBosunViewModel {
  final VegasdddDeviceProfile vegasdddDeviceProfileInstance;
  final VegasdddAnalyticsSpyService vegasdddAnalyticsSpyInstance;

  VegasdddBosunViewModel({
    required this.vegasdddDeviceProfileInstance,
    required this.vegasdddAnalyticsSpyInstance,
  });

  Map<String, dynamic> vegasdddDeviceMap(String? vegasdddFcmToken) =>
      vegasdddDeviceProfileInstance.vegasdddToMap(
          fcmToken: vegasdddFcmToken);

  Map<String, dynamic> vegasdddAppsFlyerPayload(
      String? vegasdddToken, {
        String? vegasdddDeepLink,
      }) {
    final Map<String, dynamic> vegasdddOnelinkData =
        vegasdddAnalyticsSpyInstance.vegasdddAppsFlyerOneLinkData ??
            <String, dynamic>{};

    return <String, dynamic>{
      'content': <String, dynamic>{
        'af_data': vegasdddAnalyticsSpyInstance.vegasdddAppsFlyerData,
        'af_id': vegasdddAnalyticsSpyInstance.vegasdddAppsFlyerUid,
        'fb_app_name': 'vegddd',
        'app_name': 'vegddd',
        'onelink': vegasdddOnelinkData,
        'bundle_identifier': 'com.vegddd.vegddd.vegddd',
        'app_version': '1.4.1',
        'apple_id': '6788787398',
        'fcm_token': vegasdddToken ?? 'no_token',
        'device_id':
        vegasdddDeviceProfileInstance.vegasdddDeviceId ?? 'no_device',
        'instance_id':
        vegasdddDeviceProfileInstance.vegasdddSessionId ?? 'no_instance',
        'platform':
        vegasdddDeviceProfileInstance.vegasdddPlatformName ?? 'no_type',
        'os_version':
        vegasdddDeviceProfileInstance.vegasdddOsVersion ?? 'no_os',
        'language':
        vegasdddDeviceProfileInstance.vegasdddLanguageCode ?? 'en',
        'timezone':
        vegasdddDeviceProfileInstance.vegasdddTimezoneName ?? 'UTC',
        'push_enabled':
        vegasdddDeviceProfileInstance.vegasdddPushEnabled,
        'useruid': vegasdddAnalyticsSpyInstance.vegasdddAppsFlyerUid,
        'safearea':
        vegasdddDeviceProfileInstance.vegasdddSafeAreaEnabled,
        'safearea_color':
        vegasdddDeviceProfileInstance.vegasdddSafeAreaColor ?? '',
        'useragent':
        vegasdddDeviceProfileInstance.vegasdddBaseUserAgent ??
            'unknown_useragent',
        'push': vegasdddDeviceProfileInstance.vegasdddLastPushData ??
            <String, dynamic>{},
        'deep': vegasdddDeepLink,
        'fpscashier':
        vegasdddDeviceProfileInstance.vegasdddSafecasher,
      },
    };
  }
}

class VegasdddCourierService {
  final VegasdddBosunViewModel vegasdddBosun;
  final InAppWebViewController? Function()
  vegasdddGetWebViewController;

  VegasdddCourierService({
    required this.vegasdddBosun,
    required this.vegasdddGetWebViewController,
  });

  Future<InAppWebViewController?> _vegasdddWaitForController({
    Duration vegasdddTimeout = const Duration(seconds: 10),
    Duration vegasdddInterval = const Duration(milliseconds: 200),
  }) async {
    final VegasdddLoggerService vegasdddLogger =
    VegasdddLoggerService();
    final DateTime vegasdddStart = DateTime.now();

    while (DateTime.now().difference(vegasdddStart) < vegasdddTimeout) {
      final InAppWebViewController? vegasdddC =
      vegasdddGetWebViewController();
      if (vegasdddC != null) {
        return vegasdddC;
      }
      await Future<void>.delayed(vegasdddInterval);
    }

    vegasdddLogger.vegasdddLogWarn(
        '_vegasdddWaitForController: timeout, controller is still null');
    return null;
  }

  Future<void> vegasdddPutDeviceToLocalStorage(
      String? vegasdddToken) async {
    final InAppWebViewController? vegasdddController =
    await _vegasdddWaitForController();
    if (vegasdddController == null) return;

    final Map<String, dynamic> vegasdddMap =
    vegasdddBosun.vegasdddDeviceMap(vegasdddToken);
    VegasdddLoggerService().vegasdddLogInfo(
        "applocal (${jsonEncode(vegasdddMap)});");

    await vegasdddSaveJsonToLocalStorageAndPrefs(
     vegasdddController:vegasdddController, vegasdddKey: 'app_data', vegasdddData: vegasdddMap,
    );
  }

  Future<void> vegasdddSendRawToPage(
      String? vegasdddToken, {
        String? vegasdddDeepLink,
      }) async {
    final InAppWebViewController? vegasdddController =
    await _vegasdddWaitForController();
    if (vegasdddController == null) return;

    final Map<String, dynamic> vegasdddPayload =
    vegasdddBosun.vegasdddAppsFlyerPayload(
      vegasdddToken,
      vegasdddDeepLink: vegasdddDeepLink,
    );

    final String vegasdddJsonString = jsonEncode(vegasdddPayload);

    VegasdddLoggerService()
        .vegasdddLogInfo('SendRawData: $vegasdddJsonString');

    final String vegasdddJsSafeJson = jsonEncode(vegasdddJsonString);
    final String vegasdddJsCode = 'sendRawData($vegasdddJsSafeJson);';

    try {
      await vegasdddController.evaluateJavascript(
          source: vegasdddJsCode);
    } catch (vegasdddE, vegasdddSt) {
      VegasdddLoggerService().vegasdddLogError(
          'vegasdddSendRawToPage evaluateJavascript error: $vegasdddE\n$vegasdddSt');
    }
  }
}

// ============================================================================
// Статистика
// ============================================================================

Future<String> vegasdddResolveFinalUrl(
    String vegasdddStartUrl, {
      int vegasdddMaxHops = 10,
    }) async {
  final HttpClient vegasdddHttpClient = HttpClient();

  try {
    Uri vegasdddCurrentUri = Uri.parse(vegasdddStartUrl);

    for (int vegasdddIndex = 0;
    vegasdddIndex < vegasdddMaxHops;
    vegasdddIndex++) {
      final HttpClientRequest vegasdddRequest =
      await vegasdddHttpClient.getUrl(vegasdddCurrentUri);
      vegasdddRequest.followRedirects = false;
      final HttpClientResponse vegasdddResponse =
      await vegasdddRequest.close();

      if (vegasdddResponse.isRedirect) {
        final String? vegasdddLocationHeader =
        vegasdddResponse.headers.value(
            HttpHeaders.locationHeader);
        if (vegasdddLocationHeader == null ||
            vegasdddLocationHeader.isEmpty) {
          break;
        }

        final Uri vegasdddNextUri =
        Uri.parse(vegasdddLocationHeader);
        vegasdddCurrentUri = vegasdddNextUri.hasScheme
            ? vegasdddNextUri
            : vegasdddCurrentUri.resolveUri(vegasdddNextUri);
        continue;
      }

      return vegasdddCurrentUri.toString();
    }

    return vegasdddCurrentUri.toString();
  } catch (vegasdddError) {
    print('goldenLuxuryResolveFinalUrl error: $vegasdddError');
    return vegasdddStartUrl;
  } finally {
    vegasdddHttpClient.close(force: true);
  }
}

Future<void> vegasdddPostStat({
  required String vegasdddEvent,
  required int vegasdddTimeStart,
  required String vegasdddUrl,
  required int vegasdddTimeFinish,
  required String vegasdddAppSid,
  int? vegasdddFirstPageLoadTs,
}) async {
  try {
    final String vegasdddResolvedUrl =
    await vegasdddResolveFinalUrl(vegasdddUrl);

    final Map<String, dynamic> vegasdddPayload =
    <String, dynamic>{
      'event': vegasdddEvent,
      'timestart': vegasdddTimeStart,
      'timefinsh': vegasdddTimeFinish,
      'url': vegasdddResolvedUrl,
      'appleID': '6788787398',
      'open_count': '$vegasdddAppSid/$vegasdddTimeStart',
    };

    print('goldenLuxuryStat $vegasdddPayload');

    final http.Response vegasdddResponse = await http.post(
      Uri.parse('$vegasdddStatEndpoint/$vegasdddAppSid'),
      headers: <String, String>{
        'Content-Type': 'application/json',
      },
      body: jsonEncode(vegasdddPayload),
    );

    print(
        'goldenLuxuryStat resp=${vegasdddResponse.statusCode} body=${vegasdddResponse.body}');
  } catch (vegasdddError) {
    print('goldenLuxuryPostStat error: $vegasdddError');
  }
}

// ============================================================================
// Открытие неизвестных кастомных схем (otpauth и т.п.) во внешнем приложении
// ============================================================================

Future<bool> vegasdddTryOpenUnknownSchemeExternally(
    Uri vegasdddUri) async {
  try {
    final bool vegasdddCan = await canLaunchUrl(vegasdddUri);
    if (!vegasdddCan) {
      print(
          'vegasdddTryOpenUnknownSchemeExternally: no handler for $vegasdddUri');
      return false;
    }
    final bool vegasdddOk = await launchUrl(
      vegasdddUri,
      mode: LaunchMode.externalApplication,
    );
    print(
        'vegasdddTryOpenUnknownSchemeExternally: launched=$vegasdddOk uri=$vegasdddUri');
    return vegasdddOk;
  } catch (vegasdddE) {
    print(
        'vegasdddTryOpenUnknownSchemeExternally error: $vegasdddE; uri=$vegasdddUri');
    return false;
  }
}

bool vegasdddIsCancelledLoadError({
  String? vegasdddDescription,
  dynamic vegasdddType,
}) {
  final String vegasdddDesc =
  (vegasdddDescription ?? '').toLowerCase();
  final String vegasdddTypeString =
  (vegasdddType?.toString() ?? '').toLowerCase();
  return vegasdddDesc.contains('-999') ||
      vegasdddDesc.contains('cancelled') ||
      vegasdddDesc.contains('canceled') ||
      vegasdddTypeString.contains('cancelled') ||
      vegasdddTypeString.contains('canceled');
}

// ============================================================================
// Банковские утилиты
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
    if (vegasdddHost == vegasdddBankHost ||
        vegasdddHost.endsWith('.$vegasdddBankHost')) {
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

    if ((vegasdddUri.scheme == 'http' ||
        vegasdddUri.scheme == 'https') &&
        vegasdddIsBankDomain(vegasdddUri)) {
      final bool vegasdddOk = await launchUrl(
        vegasdddUri,
        mode: LaunchMode.externalApplication,
      );
      return vegasdddOk;
    }
  } catch (vegasdddE) {
    print('vegasdddOpenBank error: $vegasdddE; url=$vegasdddUri');
  }
  return false;
}

// ============================================================================
// Главный WebView — Harbor
// ============================================================================

class VegasdddHarbor extends StatefulWidget {
  final String? vegasdddSignal;

  const VegasdddHarbor({super.key, required this.vegasdddSignal});

  @override
  State<VegasdddHarbor> createState() => _VegasdddHarborState();
}

class _VegasdddHarborState extends State<VegasdddHarbor>
    with WidgetsBindingObserver {
  InAppWebViewController? vegasdddWebViewController;

  InAppWebViewController? vegasdddPopupWebViewController;
  bool _vegasdddIsPopupVisible = false;
  String? _vegasdddPopupUrl;
  CreateWindowAction? _vegasdddPopupCreateAction;

  bool _vegasdddPopupCanGoBack = false;
  String? _vegasdddPopupCurrentUrl;

  bool _vegasdddIsOpeningExternalNewTab = false;
  final Set<String> _vegasdddHandledNewTabUrls = <String>{};

  Timer? _vegasdddParentInstallTimer;
  Timer? _vegasdddPopupInstallTimer;

  final String vegasdddHomeUrl =
      'https://apisrc.vegddd.site/';

  int vegasdddWebViewKeyCounter = 0;
  DateTime? vegasdddSleepAt;
  bool vegasdddVeilVisible = false;
  double vegasdddWarmProgress = 0.0;
  late Timer vegasdddWarmTimer;
  final int vegasdddWarmSeconds = 6;
  bool vegasdddCoverVisible = true;

  bool vegasdddLoadedOnceSent = false;
  int? vegasdddFirstPageTimestamp;

  VegasdddCourierService? vegasdddCourier;
  VegasdddBosunViewModel? vegasdddBosunInstance;

  String vegasdddCurrentUrl = '';
  int vegasdddStartLoadTimestamp = 0;

  final VegasdddDeviceProfile vegasdddDeviceProfileInstance =
  VegasdddDeviceProfile();
  final VegasdddAnalyticsSpyService vegasdddAnalyticsSpyInstance =
  VegasdddAnalyticsSpyService();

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

  final Set<String> vegasdddExternalHosts = <String>{
    't.me',
    'telegram.me',
    'telegram.dog',
    'wa.me',
    'api.whatsapp.com',
    'chat.whatsapp.com',
    'm.me',
    'signal.me',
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

  String? vegasdddDeepLinkFromPush;

  String? _vegasdddBaseUserAgent;
  String _vegasdddCurrentUserAgent = "";
  String? _vegasdddCurrentUrl;

  String? _vegasdddServerUserAgent;

  bool _vegasdddSafeAreaEnabled = false;
  Color _vegasdddSafeAreaBackgroundColor =
  const Color(0xFF000000);

  bool _vegasdddStartupSendRawDone = false;

  String? _vegasdddPendingLoadedJs;

  bool _vegasdddLoadedJsExecutedOnce = false;

  bool _vegasdddIsInGoogleAuth = false;

  List<String> _vegasdddButtonWhitelist = <String>[];
  bool _vegasdddShowBackButton = false;

  bool _vegasdddBackButtonHiddenAfterTap = false;

  bool _vegasdddIsCurrentlyOnGoogle = false;

  static const MethodChannel _vegasdddAppsFlyerDeepLinkChannel =
  MethodChannel('appsflyer_deeplink_channel');

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    vegasdddFirstPageTimestamp =
        DateTime.now().millisecondsSinceEpoch;
    _vegasdddCurrentUrl = vegasdddHomeUrl;

    Future<void>.delayed(const Duration(seconds: 2), () {
      if (mounted) {
        setState(() {
          vegasdddCoverVisible = false;
        });
      }
    });

    Future<void>.delayed(const Duration(seconds: 7), () {
      if (!mounted) return;
      setState(() {
        vegasdddVeilVisible = true;
      });
    });

    _vegasdddBindPushChannelFromAppDelegate();
    _vegasdddBindAppsFlyerDeepLinkChannel();
    vegasdddBootHarbor();
  }

  bool _vegasdddIsAboutBlankUrl(String? vegasdddValue) {
    final String vegasdddU =
    (vegasdddValue ?? '').trim().toLowerCase();
    return vegasdddU.isEmpty ||
        vegasdddU == 'about:blank' ||
        vegasdddU.startsWith('about:blank');
  }

  bool _vegasdddIsAboutBlankUri(Uri? vegasdddUri) =>
      _vegasdddIsAboutBlankUrl(vegasdddUri?.toString());

  void _vegasdddBindAppsFlyerDeepLinkChannel() {
    _vegasdddAppsFlyerDeepLinkChannel
        .setMethodCallHandler((MethodCall vegasdddCall) async {
      if (vegasdddCall.method == 'onDeepLink') {
        try {
          final dynamic vegasdddArgs = vegasdddCall.arguments;

          Map<String, dynamic> vegasdddPayload;

          print(" Data Deepl link ${vegasdddArgs.toString()}");
          if (vegasdddArgs is Map) {
            vegasdddPayload =
            Map<String, dynamic>.from(vegasdddArgs as Map);
          } else if (vegasdddArgs is String) {
            vegasdddPayload = jsonDecode(vegasdddArgs)
            as Map<String, dynamic>;
          } else {
            vegasdddPayload = <String, dynamic>{
              'raw': vegasdddArgs.toString()
            };
          }

          VegasdddLoggerService().vegasdddLogInfo(
            'AppsFlyer onDeepLink from iOS: $vegasdddPayload',
          );

          final dynamic vegasdddRaw = vegasdddPayload['raw'];
          if (vegasdddRaw is Map) {
            final Map<String, dynamic> vegasdddNormalized =
            Map<String, dynamic>.from(vegasdddRaw as Map);

            print("One Link Data $vegasdddNormalized");
            vegasdddAnalyticsSpyInstance
                .vegasdddSetOneLinkData(vegasdddNormalized);

            _vegasdddHandleOneLinkDeepNavigation(
                vegasdddNormalized);
          } else {
            vegasdddAnalyticsSpyInstance
                .vegasdddSetOneLinkData(vegasdddPayload);
            _vegasdddHandleOneLinkDeepNavigation(vegasdddPayload);
          }
        } catch (vegasdddE, vegasdddSt) {
          VegasdddLoggerService().vegasdddLogError(
              'Error in onDeepLink handler: $vegasdddE\n$vegasdddSt');
        }
      }
    });
  }

  /// Обработка OneLink deep link — навигация внутри WebView, а не во внешний браузер
  void _vegasdddHandleOneLinkDeepNavigation(
      Map<String, dynamic> vegasdddData) {
    try {
      String? vegasdddTargetUrl;

      if (vegasdddData.containsKey('deep_link_value') &&
          vegasdddData['deep_link_value'] != null) {
        final String vegasdddDlv =
        vegasdddData['deep_link_value'].toString().trim();
        if (vegasdddDlv.startsWith('http://') ||
            vegasdddDlv.startsWith('https://')) {
          vegasdddTargetUrl = vegasdddDlv;
        }
      }

      if (vegasdddTargetUrl == null &&
          vegasdddData.containsKey('af_dp') &&
          vegasdddData['af_dp'] != null) {
        final String vegasdddAfDp =
        vegasdddData['af_dp'].toString().trim();
        if (vegasdddAfDp.startsWith('http://') ||
            vegasdddAfDp.startsWith('https://')) {
          vegasdddTargetUrl = vegasdddAfDp;
        }
      }

      if (vegasdddTargetUrl == null &&
          vegasdddData.containsKey('link') &&
          vegasdddData['link'] != null) {
        final String vegasdddLink =
        vegasdddData['link'].toString().trim();
        if (vegasdddLink.startsWith('http://') ||
            vegasdddLink.startsWith('https://')) {
          vegasdddTargetUrl = vegasdddLink;
        }
      }

      if (vegasdddTargetUrl == null &&
          vegasdddData.containsKey('clickURL') &&
          vegasdddData['clickURL'] != null) {
        final String vegasdddClickUrl =
        vegasdddData['clickURL'].toString().trim();
        if (vegasdddClickUrl.startsWith('http://') ||
            vegasdddClickUrl.startsWith('https://')) {
          vegasdddTargetUrl = vegasdddClickUrl;
        }
      }

      if (vegasdddTargetUrl != null &&
          vegasdddTargetUrl.isNotEmpty) {
        VegasdddLoggerService().vegasdddLogInfo(
            'OneLink deep navigation: loading $vegasdddTargetUrl in WebView');
        vegasdddDeepLinkFromPush = vegasdddTargetUrl;

        Future<void>.delayed(const Duration(milliseconds: 500), () {
          vegasdddNavigateToUri(vegasdddTargetUrl!);
        });
      } else {
        VegasdddLoggerService().vegasdddLogInfo(
            'OneLink deep navigation: no target URL found in data, '
                'sending data to page via sendRawData');
      }
    } catch (vegasdddE, vegasdddSt) {
      VegasdddLoggerService().vegasdddLogError(
          '_vegasdddHandleOneLinkDeepNavigation error: $vegasdddE\n$vegasdddSt');
    }
  }

  void _vegasdddBindPushChannelFromAppDelegate() {
    const MethodChannel vegasdddPushChannel =
    MethodChannel('com.example.fcm/push');

    vegasdddPushChannel
        .setMethodCallHandler((MethodCall vegasdddCall) async {
      if (vegasdddCall.method == 'setPushData') {
        try {
          Map<String, dynamic> vegasdddPushData;
          if (vegasdddCall.arguments is Map) {
            vegasdddPushData =
            Map<String, dynamic>.from(vegasdddCall.arguments);
            print("Get Push Data $vegasdddPushData");
          } else if (vegasdddCall.arguments is String) {
            vegasdddPushData = jsonDecode(
              vegasdddCall.arguments as String,
            ) as Map<String, dynamic>;
          } else {
            vegasdddPushData = <String, dynamic>{
              'raw': vegasdddCall.arguments.toString()
            };
          }

          VegasdddLoggerService().vegasdddLogInfo(
              'Got push data from AppDelegate: $vegasdddPushData');

          vegasdddDeviceProfileInstance.vegasdddLastPushData =
              vegasdddPushData;

          final dynamic vegasdddUriRaw =
              vegasdddPushData['uri'] ??
                  vegasdddPushData['deep_link'];
          if (vegasdddUriRaw != null &&
              vegasdddUriRaw.toString().isNotEmpty) {
            final String vegasdddU = vegasdddUriRaw.toString();
            vegasdddDeepLinkFromPush = vegasdddU;
            await vegasdddSaveCachedDeep(vegasdddU);
          }
        } catch (vegasdddE, vegasdddSt) {
          VegasdddLoggerService().vegasdddLogError(
              'setPushData handler error: $vegasdddE\n$vegasdddSt');
        }
      }
    });
  }

  bool _vegasdddIsGoogleUrl(Uri vegasdddUri) {
    final String vegasdddFull =
    vegasdddUri.toString().toLowerCase();
    return vegasdddFull.contains('google.com') ||
        vegasdddFull.contains('accounts.google.') ||
        vegasdddFull.contains('googleusercontent.com') ||
        vegasdddFull.contains('gstatic.com');
  }

  Future<void> _vegasdddApplyGoogleUserAgent() async {
    if (vegasdddWebViewController == null) return;

    const String vegasdddGoogleUa = 'random';

    if (_vegasdddCurrentUserAgent == vegasdddGoogleUa) {
      VegasdddLoggerService().vegasdddLogInfo(
          '[UA] Already set to "random" for Google, skip');
      return;
    }

    VegasdddLoggerService().vegasdddLogInfo(
        '[UA] Applying GOOGLE User-Agent: $vegasdddGoogleUa');

    try {
      await vegasdddWebViewController!.setSettings(
        settings: InAppWebViewSettings(userAgent: vegasdddGoogleUa),
      );
      _vegasdddCurrentUserAgent = vegasdddGoogleUa;
      _vegasdddIsCurrentlyOnGoogle = true;
      print(
          '[UA] GOOGLE WEBVIEW USER AGENT: $_vegasdddCurrentUserAgent');
    } catch (vegasdddE) {
      VegasdddLoggerService().vegasdddLogError(
          'Error setting Google User-Agent: $vegasdddE');
    }
  }

  Future<void> _vegasdddApplyGoogleUserAgentForPopup() async {
    if (vegasdddPopupWebViewController == null) return;

    const String vegasdddGoogleUa = 'random';

    VegasdddLoggerService().vegasdddLogInfo(
        '[UA] Applying GOOGLE User-Agent to POPUP: $vegasdddGoogleUa');

    try {
      await vegasdddPopupWebViewController!.setSettings(
        settings: InAppWebViewSettings(userAgent: vegasdddGoogleUa),
      );
      print('[UA] GOOGLE POPUP USER AGENT: $vegasdddGoogleUa');
    } catch (vegasdddE) {
      VegasdddLoggerService().vegasdddLogError(
          'Error setting Google User-Agent for popup: $vegasdddE');
    }
  }

  Future<void> _vegasdddUpdateUserAgentFromServerPayload(
      Map<dynamic, dynamic> vegasdddRoot) async {
    String? vegasdddFullUa;
    String? vegasdddUaTail;

    final dynamic vegasdddContent = vegasdddRoot['content'];
    if (vegasdddContent is Map) {
      if (vegasdddContent['fullua'] != null &&
          vegasdddContent['fullua']
              .toString()
              .trim()
              .isNotEmpty) {
        vegasdddFullUa =
            vegasdddContent['fullua'].toString().trim();
      }
      if (vegasdddContent['uatail'] != null &&
          vegasdddContent['uatail']
              .toString()
              .trim()
              .isNotEmpty) {
        vegasdddUaTail =
            vegasdddContent['uatail'].toString().trim();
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
      vegasdddUaTail =
          vegasdddRoot['uatail'].toString().trim();
    }

    if (vegasdddUaTail == null) {
      final dynamic vegasdddAdata = vegasdddRoot['adata'];
      if (vegasdddAdata is Map &&
          vegasdddAdata['uatail'] != null &&
          vegasdddAdata['uatail']
              .toString()
              .trim()
              .isNotEmpty) {
        vegasdddUaTail =
            vegasdddAdata['uatail'].toString().trim();
      }
    }

    await _vegasdddApplyUserAgent(
      vegasdddFullUa: vegasdddFullUa,
      vegasdddUaTail: vegasdddUaTail,
    );
  }

  Future<void> _vegasdddApplyUserAgent({
    String? vegasdddFullUa,
    String? vegasdddUaTail,
  }) async {
    if (vegasdddWebViewController == null) return;

    if (_vegasdddBaseUserAgent == null ||
        _vegasdddBaseUserAgent!.trim().isEmpty) {
      try {
        final vegasdddUa =
        await vegasdddWebViewController!.evaluateJavascript(
          source: "navigator.userAgent",
        );
        if (vegasdddUa is String &&
            vegasdddUa.trim().isNotEmpty) {
          _vegasdddBaseUserAgent = vegasdddUa.trim();
          _vegasdddCurrentUserAgent = _vegasdddBaseUserAgent!;
          vegasdddDeviceProfileInstance.vegasdddBaseUserAgent =
              _vegasdddBaseUserAgent;
          VegasdddLoggerService().vegasdddLogInfo(
              'Base User-Agent detected: $_vegasdddBaseUserAgent');
        }
      } catch (vegasdddE) {
        VegasdddLoggerService().vegasdddLogWarn(
            'Failed to get base userAgent from JS: $vegasdddE');
      }
    }

    if (_vegasdddBaseUserAgent == null ||
        _vegasdddBaseUserAgent!.trim().isEmpty) {
      VegasdddLoggerService().vegasdddLogWarn(
          'Base User-Agent is still null/empty, skip UA update');
      return;
    }

    VegasdddLoggerService().vegasdddLogInfo(
        'Server UA payload: fullua="$vegasdddFullUa", uatail="$vegasdddUaTail", base="$_vegasdddBaseUserAgent"');

    String vegasdddNewUa;
    if (vegasdddFullUa != null &&
        vegasdddFullUa.trim().isNotEmpty) {
      vegasdddNewUa = vegasdddFullUa.trim();
    } else if (vegasdddUaTail != null &&
        vegasdddUaTail.trim().isNotEmpty) {
      vegasdddNewUa =
      "${_vegasdddBaseUserAgent!}/${vegasdddUaTail.trim()}";
    } else {
      vegasdddNewUa = "${_vegasdddBaseUserAgent!}";
    }

    _vegasdddServerUserAgent = vegasdddNewUa;
    VegasdddLoggerService().vegasdddLogInfo(
        'Server UA calculated and stored: $_vegasdddServerUserAgent');
  }

  Future<void> _vegasdddApplyNormalUserAgentIfNeeded() async {
    if (vegasdddWebViewController == null) return;

    if (_vegasdddIsCurrentlyOnGoogle) {
      VegasdddLoggerService().vegasdddLogInfo(
          '[UA] Currently on Google page, keeping "random" UA');
      return;
    }

    final String vegasdddTargetUa =
        _vegasdddServerUserAgent ??
            _vegasdddBaseUserAgent ??
            'random';

    if (vegasdddTargetUa == _vegasdddCurrentUserAgent) {
      VegasdddLoggerService().vegasdddLogInfo(
          'Normal UA unchanged, keeping: $_vegasdddCurrentUserAgent');
      return;
    }

    VegasdddLoggerService().vegasdddLogInfo(
        'Applying NORMAL WebView User-Agent: $vegasdddTargetUa');

    try {
      await vegasdddWebViewController!.setSettings(
        settings: InAppWebViewSettings(userAgent: vegasdddTargetUa),
      );
      _vegasdddCurrentUserAgent = vegasdddTargetUa;
      print(
          '[UA] NORMAL WEBVIEW USER AGENT: $_vegasdddCurrentUserAgent');
    } catch (vegasdddE) {
      VegasdddLoggerService().vegasdddLogError(
          'Error while setting normal User-Agent "$vegasdddTargetUa": $vegasdddE');
    }
  }

  Future<void> _vegasdddSwitchUserAgentForUrl(
      Uri? vegasdddUri) async {
    if (vegasdddUri == null) return;

    if (_vegasdddIsGoogleUrl(vegasdddUri)) {
      _vegasdddIsCurrentlyOnGoogle = true;
      await _vegasdddApplyGoogleUserAgent();
    } else {
      if (_vegasdddIsCurrentlyOnGoogle) {
        _vegasdddIsCurrentlyOnGoogle = false;
      }
      await _vegasdddApplyNormalUserAgentIfNeeded();
    }
  }

  Future<void> vegasdddPrintJsUserAgent() async {
    if (vegasdddWebViewController == null) return;

    try {
      final vegasdddUa =
      await vegasdddWebViewController!.evaluateJavascript(
        source: "navigator.userAgent",
      );

      if (vegasdddUa is String) {
        print('[JS UA] navigator.userAgent = $vegasdddUa');
      } else {
        print(
            '[JS UA] navigator.userAgent (non-string) = $vegasdddUa');
      }
    } catch (vegasdddE, vegasdddSt) {
      print(
          'Error reading navigator.userAgent: $vegasdddE\n$vegasdddSt');
    }
  }

  Future<void> vegasdddDebugPrintCurrentUserAgent() async {
    VegasdddLoggerService().vegasdddLogInfo(
        '[STATE UA] _vegasdddCurrentUserAgent = $_vegasdddCurrentUserAgent');
    await vegasdddPrintJsUserAgent();
  }

  Future<void> vegasdddLoadLoadedFlag() async {
    final SharedPreferences vegasdddPrefs =
    await SharedPreferences.getInstance();
    vegasdddLoadedOnceSent =
        vegasdddPrefs.getBool(vegasdddLoadedOnceKey) ?? false;
  }

  Future<void> vegasdddSaveLoadedFlag() async {
    final SharedPreferences vegasdddPrefs =
    await SharedPreferences.getInstance();
    await vegasdddPrefs.setBool(vegasdddLoadedOnceKey, true);
    vegasdddLoadedOnceSent = true;
  }

  Future<void> vegasdddLoadCachedDeep() async {
    try {
      final SharedPreferences vegasdddPrefs =
      await SharedPreferences.getInstance();
      final String? vegasdddCached =
      vegasdddPrefs.getString(vegasdddCachedDeepKey);
      if ((vegasdddCached ?? '').isNotEmpty) {
        vegasdddDeepLinkFromPush = vegasdddCached;
      }
    } catch (_) {}
  }

  Future<void> vegasdddSaveCachedDeep(String vegasdddUri) async {
    try {
      final SharedPreferences vegasdddPrefs =
      await SharedPreferences.getInstance();
      await vegasdddPrefs.setString(
          vegasdddCachedDeepKey, vegasdddUri);
    } catch (_) {}
  }

  Future<void> vegasdddSendLoadedOnce({
    required String vegasdddUrl,
    required int vegasdddTimestart,
  }) async {
    if (vegasdddLoadedOnceSent) return;

    final int vegasdddNow =
        DateTime.now().millisecondsSinceEpoch;

    await vegasdddPostStat(
      vegasdddEvent: 'Loaded',
      vegasdddTimeStart: vegasdddTimestart,
      vegasdddTimeFinish: vegasdddNow,
      vegasdddUrl: vegasdddUrl,
      vegasdddAppSid: vegasdddAnalyticsSpyInstance
          .vegasdddAppsFlyerUid,
      vegasdddFirstPageLoadTs: vegasdddFirstPageTimestamp,
    );

    await vegasdddSaveLoadedFlag();
  }

  void vegasdddBootHarbor() {
    vegasdddStartWarmProgress();
    vegasdddWireFcmHandlers();
    vegasdddAnalyticsSpyInstance.vegasdddStartTracking(
      vegasdddOnUpdate: () => setState(() {}),
    );
    vegasdddBindNotificationTap();
    vegasdddPrepareDeviceProfile();
  }

  void vegasdddWireFcmHandlers() {
    FirebaseMessaging.onMessage
        .listen((RemoteMessage vegasdddMessage) async {
      final dynamic vegasdddLink = vegasdddMessage.data['uri'];
      if (vegasdddLink != null) {
        final String vegasdddUri = vegasdddLink.toString();
        vegasdddDeepLinkFromPush = vegasdddUri;
        await vegasdddSaveCachedDeep(vegasdddUri);
      } else {
        vegasdddResetHomeAfterDelay();
      }
    });

    FirebaseMessaging.onMessageOpenedApp
        .listen((RemoteMessage vegasdddMessage) async {
      final dynamic vegasdddLink =
      vegasdddMessage.data['uri'];
      if (vegasdddLink != null) {
        final String vegasdddUri = vegasdddLink.toString();
        vegasdddDeepLinkFromPush = vegasdddUri;
        await vegasdddSaveCachedDeep(vegasdddUri);

        vegasdddNavigateToUri(vegasdddUri);

        await vegasdddPushDeviceInfo();
        await vegasdddPushAppsFlyerData();
      } else {
        vegasdddResetHomeAfterDelay();
      }
    });
  }

  void vegasdddBindNotificationTap() {
    MethodChannel('com.example.fcm/notification')
        .setMethodCallHandler((MethodCall vegasdddCall) async {
      if (vegasdddCall.method == 'onNotificationTap') {
        final Map<String, dynamic> vegasdddPayload =
        Map<String, dynamic>.from(vegasdddCall.arguments);
        final String? vegasdddUriRaw =
        vegasdddPayload['uri']?.toString();

        if (vegasdddUriRaw != null &&
            vegasdddUriRaw.isNotEmpty &&
            !vegasdddUriRaw.contains('Нет URI')) {
          final String vegasdddUri = vegasdddUriRaw;
          vegasdddDeepLinkFromPush = vegasdddUri;
          await vegasdddSaveCachedDeep(vegasdddUri);

          if (!context.mounted) return;

          Navigator.pushAndRemoveUntil(
            context,
            MaterialPageRoute<Widget>(
              builder: (BuildContext vegasdddContext) =>
                  VegasdddTableView(vegasdddUri),
            ),
                (Route<dynamic> vegasdddRoute) => false,
          );

          await vegasdddPushDeviceInfo();
          await vegasdddPushAppsFlyerData();
        }
      }
    });
  }

  Future<void> vegasdddPrepareDeviceProfile() async {
    try {
      await vegasdddDeviceProfileInstance.vegasdddInitialize();

      final FirebaseMessaging vegasdddMessaging =
          FirebaseMessaging.instance;
      final NotificationSettings vegasdddSettings =
      await vegasdddMessaging.requestPermission(
        alert: true,
        badge: true,
        sound: true,
      );

      vegasdddDeviceProfileInstance.vegasdddPushEnabled =
          vegasdddSettings.authorizationStatus ==
              AuthorizationStatus.authorized ||
              vegasdddSettings.authorizationStatus ==
                  AuthorizationStatus.provisional;

      await vegasdddLoadLoadedFlag();
      await vegasdddLoadCachedDeep();

      vegasdddBosunInstance = VegasdddBosunViewModel(
        vegasdddDeviceProfileInstance:
        vegasdddDeviceProfileInstance,
        vegasdddAnalyticsSpyInstance:
        vegasdddAnalyticsSpyInstance,
      );

      vegasdddCourier = VegasdddCourierService(
        vegasdddBosun: vegasdddBosunInstance!,
        vegasdddGetWebViewController: () =>
        vegasdddWebViewController,
      );
    } catch (vegasdddError) {
      VegasdddLoggerService().vegasdddLogError(
          'prepareDeviceProfile fail: $vegasdddError');
    }
  }

  void vegasdddNavigateToUri(String vegasdddLink) async {
    try {
      await vegasdddWebViewController?.loadUrl(
        urlRequest: URLRequest(url: WebUri(vegasdddLink)),
      );
    } catch (vegasdddError) {
      VegasdddLoggerService()
          .vegasdddLogError('navigate error: $vegasdddError');
    }
  }

  void vegasdddResetHomeAfterDelay() {
    Future<void>.delayed(const Duration(seconds: 3), () {
      try {
        vegasdddWebViewController?.loadUrl(
          urlRequest: URLRequest(url: WebUri(vegasdddHomeUrl)),
        );
      } catch (_) {}
    });
  }

  String? _vegasdddResolveTokenForShip() {
    if (widget.vegasdddSignal != null &&
        widget.vegasdddSignal!.isNotEmpty) {
      return widget.vegasdddSignal;
    }
    return null;
  }

  Future<void> _vegasdddSendAllDataToPageTwice() async {
    await vegasdddPushDeviceInfo();

    Future<void>.delayed(const Duration(seconds: 6), () async {
      await vegasdddPushDeviceInfo();
      await vegasdddPushAppsFlyerData();
    });
  }

  Future<void> vegasdddPushDeviceInfo() async {
    final String? vegasdddToken = _vegasdddResolveTokenForShip();

    try {
      await vegasdddCourier
          ?.vegasdddPutDeviceToLocalStorage(vegasdddToken);
    } catch (vegasdddError) {
      VegasdddLoggerService()
          .vegasdddLogError('pushDeviceInfo error: $vegasdddError');
    }
  }

  Future<void> vegasdddPushAppsFlyerData() async {
    final String? vegasdddToken = _vegasdddResolveTokenForShip();

    try {
      await vegasdddCourier?.vegasdddSendRawToPage(
        vegasdddToken,
        vegasdddDeepLink: vegasdddDeepLinkFromPush,
      );
    } catch (vegasdddError) {
      VegasdddLoggerService().vegasdddLogError(
          'pushAppsFlyerData error: $vegasdddError');
    }
  }

  void vegasdddStartWarmProgress() {
    int vegasdddTick = 0;
    vegasdddWarmProgress = 0.0;

    vegasdddWarmTimer =
        Timer.periodic(const Duration(milliseconds: 100),
                (Timer vegasdddTimer) {
              if (!mounted) return;

              setState(() {
                vegasdddTick++;
                vegasdddWarmProgress =
                    vegasdddTick / (vegasdddWarmSeconds * 10);

                if (vegasdddWarmProgress >= 1.0) {
                  vegasdddWarmProgress = 1.0;
                  vegasdddWarmTimer.cancel();
                }
              });
            });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState vegasdddState) {
    if (vegasdddState == AppLifecycleState.paused) {
      vegasdddSleepAt = DateTime.now();
    }

    if (vegasdddState == AppLifecycleState.resumed) {
      if (Platform.isIOS && vegasdddSleepAt != null) {
        final DateTime vegasdddNow = DateTime.now();
        final Duration vegasdddDrift =
        vegasdddNow.difference(vegasdddSleepAt!);

        if (vegasdddDrift >
            const Duration(minutes: 25)) {
          vegasdddReboardHarbor();
        }
      }
      vegasdddSleepAt = null;
    }
  }

  void vegasdddReboardHarbor() {
    if (!mounted) return;

    WidgetsBinding.instance
        .addPostFrameCallback((Duration vegasdddDuration) {
      if (!mounted) return;

      Navigator.pushAndRemoveUntil(
        context,
        MaterialPageRoute<Widget>(
          builder: (BuildContext vegasdddContext) =>
              VegasdddHarbor(
                  vegasdddSignal: widget.vegasdddSignal),
        ),
            (Route<dynamic> vegasdddRoute) => false,
      );
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    vegasdddWarmTimer.cancel();

    _vegasdddParentInstallTimer?.cancel();
    _vegasdddPopupInstallTimer?.cancel();

    vegasdddWebViewController = null;
    vegasdddPopupWebViewController = null;

    super.dispose();
  }

  bool vegasdddIsBareEmail(Uri vegasdddUri) {
    final String vegasdddScheme = vegasdddUri.scheme;
    if (vegasdddScheme.isNotEmpty) return false;
    final String vegasdddRaw = vegasdddUri.toString();
    return vegasdddRaw.contains('@') &&
        !vegasdddRaw.contains(' ');
  }

  Uri vegasdddToMailto(Uri vegasdddUri) {
    final String vegasdddFull = vegasdddUri.toString();
    final List<String> vegasdddParts =
    vegasdddFull.split('?');
    final String vegasdddEmail = vegasdddParts.first;
    final Map<String, String> vegasdddQueryParams =
    vegasdddParts.length > 1
        ? Uri.splitQueryString(vegasdddParts[1])
        : <String, String>{};

    return Uri(
      scheme: 'mailto',
      path: vegasdddEmail,
      queryParameters:
      vegasdddQueryParams.isEmpty ? null : vegasdddQueryParams,
    );
  }

  Future<bool> vegasdddOpenMailExternal(Uri vegasdddMailto) async {
    try {
      final String vegasdddScheme =
      vegasdddMailto.scheme.toLowerCase();
      final String vegasdddPath =
      vegasdddMailto.path.toLowerCase();

      VegasdddLoggerService().vegasdddLogInfo(
          'vegasdddOpenMailExternal: scheme=$vegasdddScheme path=$vegasdddPath uri=$vegasdddMailto');

      if (vegasdddScheme != 'mailto') {
        final bool vegasdddOk = await launchUrl(
          vegasdddMailto,
          mode: LaunchMode.externalApplication,
        );
        VegasdddLoggerService().vegasdddLogInfo(
            'vegasdddOpenMailExternal: non-mailto result=$vegasdddOk');
        return vegasdddOk;
      }

      final bool vegasdddCan =
      await canLaunchUrl(vegasdddMailto);
      VegasdddLoggerService().vegasdddLogInfo(
          'vegasdddOpenMailExternal: canLaunchUrl(mailto) = $vegasdddCan');

      if (vegasdddCan) {
        final bool vegasdddOk = await launchUrl(
          vegasdddMailto,
          mode: LaunchMode.externalApplication,
        );
        VegasdddLoggerService().vegasdddLogInfo(
            'vegasdddOpenMailExternal: externalApplication result=$vegasdddOk');
        if (vegasdddOk) return true;
      }

      VegasdddLoggerService().vegasdddLogWarn(
          'vegasdddOpenMailExternal: no native handler for mailto, fallback to Gmail Web');
      final Uri vegasdddGmailUri =
      vegasdddGmailizeMailto(vegasdddMailto);
      final bool vegasdddWebOk =
      await vegasdddOpenWeb(vegasdddGmailUri);
      VegasdddLoggerService().vegasdddLogInfo(
          'vegasdddOpenMailExternal: Gmail Web fallback result=$vegasdddWebOk');
      return vegasdddWebOk;
    } catch (vegasdddE, vegasdddSt) {
      VegasdddLoggerService().vegasdddLogError(
          'vegasdddOpenMailExternal error: $vegasdddE\n$vegasdddSt; url=$vegasdddMailto');
      return false;
    }
  }

  Future<bool> vegasdddOpenMailWeb(Uri vegasdddMailto) async {
    final Uri vegasdddGmailUri =
    vegasdddGmailizeMailto(vegasdddMailto);
    return vegasdddOpenWeb(vegasdddGmailUri);
  }

  Uri vegasdddGmailizeMailto(Uri vegasdddMailUri) {
    final Map<String, String> vegasdddQueryParams =
        vegasdddMailUri.queryParameters;

    final Map<String, String> vegasdddParams =
    <String, String>{
      'view': 'cm',
      'fs': '1',
      if (vegasdddMailUri.path.isNotEmpty)
        'to': vegasdddMailUri.path,
      if ((vegasdddQueryParams['subject'] ?? '').isNotEmpty)
        'su': vegasdddQueryParams['subject']!,
      if ((vegasdddQueryParams['body'] ?? '').isNotEmpty)
        'body': vegasdddQueryParams['body']!,
      if ((vegasdddQueryParams['cc'] ?? '').isNotEmpty)
        'cc': vegasdddQueryParams['cc']!,
      if ((vegasdddQueryParams['bcc'] ?? '').isNotEmpty)
        'bcc': vegasdddQueryParams['bcc']!,
    };

    return Uri.https('mail.google.com', '/mail/', vegasdddParams);
  }

  bool vegasdddIsPlatformLink(Uri vegasdddUri) {
    final String vegasdddScheme =
    vegasdddUri.scheme.toLowerCase();
    if (vegasdddSpecialSchemes.contains(vegasdddScheme)) {
      return true;
    }

    if (vegasdddScheme == 'http' ||
        vegasdddScheme == 'https') {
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

  String vegasdddDigitsOnly(String vegasdddSource) =>
      vegasdddSource.replaceAll(RegExp(r'[^0-9+]'), '');

  Uri vegasdddHttpizePlatformUri(Uri vegasdddUri) {
    final String vegasdddScheme =
    vegasdddUri.scheme.toLowerCase();

    if (vegasdddScheme == 'tg' || vegasdddScheme == 'telegram') {
      final Map<String, String> vegasdddQp =
          vegasdddUri.queryParameters;
      final String? vegasdddDomain = vegasdddQp['domain'];

      if (vegasdddDomain != null &&
          vegasdddDomain.isNotEmpty) {
        return Uri.https(
          't.me',
          '/$vegasdddDomain',
          <String, String>{
            if (vegasdddQp['start'] != null)
              'start': vegasdddQp['start']!,
          },
        );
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

    if ((vegasdddScheme == 'http' ||
        vegasdddScheme == 'https') &&
        vegasdddUri.host.toLowerCase().endsWith('t.me')) {
      return vegasdddUri;
    }

    if (vegasdddScheme == 'viber') {
      return vegasdddUri;
    }

    if (vegasdddScheme == 'whatsapp') {
      final Map<String, String> vegasdddQp =
          vegasdddUri.queryParameters;
      final String? vegasdddPhone = vegasdddQp['phone'];
      final String? vegasdddText = vegasdddQp['text'];

      if (vegasdddPhone != null &&
          vegasdddPhone.isNotEmpty) {
        return Uri.https(
          'wa.me',
          '/${vegasdddDigitsOnly(vegasdddPhone)}',
          <String, String>{
            if (vegasdddText != null &&
                vegasdddText.isNotEmpty)
              'text': vegasdddText,
          },
        );
      }

      return Uri.https(
        'wa.me',
        '/',
        <String, String>{
          if (vegasdddText != null &&
              vegasdddText.isNotEmpty)
            'text': vegasdddText,
        },
      );
    }

    if ((vegasdddScheme == 'http' ||
        vegasdddScheme == 'https') &&
        (vegasdddUri.host
            .toLowerCase()
            .endsWith('wa.me') ||
            vegasdddUri.host
                .toLowerCase()
                .endsWith('whatsapp.com'))) {
      return vegasdddUri;
    }

    if (vegasdddScheme == 'skype') {
      return vegasdddUri;
    }

    if (vegasdddScheme == 'fb-messenger') {
      final String vegasdddPath =
      vegasdddUri.pathSegments.isNotEmpty
          ? vegasdddUri.pathSegments.join('/')
          : '';
      final Map<String, String> vegasdddQp =
          vegasdddUri.queryParameters;

      final String vegasdddId =
          vegasdddQp['id'] ??
              vegasdddQp['user'] ??
              vegasdddPath;

      if (vegasdddId.isNotEmpty) {
        return Uri.https(
          'm.me',
          '/$vegasdddId',
          vegasdddUri.queryParameters.isEmpty
              ? null
              : vegasdddUri.queryParameters,
        );
      }

      return Uri.https(
        'm.me',
        '/',
        vegasdddUri.queryParameters.isEmpty
            ? null
            : vegasdddUri.queryParameters,
      );
    }

    if (vegasdddScheme == 'sgnl') {
      final Map<String, String> vegasdddQp =
          vegasdddUri.queryParameters;
      final String? vegasdddPhone = vegasdddQp['phone'];
      final String? vegasdddUsername =
      vegasdddQp['username'];

      if (vegasdddPhone != null &&
          vegasdddPhone.isNotEmpty) {
        return Uri.https(
          'signal.me',
          '/#p/${vegasdddDigitsOnly(vegasdddPhone)}',
        );
      }

      if (vegasdddUsername != null &&
          vegasdddUsername.isNotEmpty) {
        return Uri.https(
          'signal.me',
          '/#u/$vegasdddUsername',
        );
      }

      final String vegasdddPath =
      vegasdddUri.pathSegments.join('/');
      if (vegasdddPath.isNotEmpty) {
        return Uri.https(
          'signal.me',
          '/$vegasdddPath',
          vegasdddUri.queryParameters.isEmpty
              ? null
              : vegasdddUri.queryParameters,
        );
      }

      return vegasdddUri;
    }

    if (vegasdddScheme == 'tel') {
      return Uri.parse(
          'tel:${vegasdddDigitsOnly(vegasdddUri.path)}');
    }

    if (vegasdddScheme == 'mailto') {
      return vegasdddUri;
    }

    if (vegasdddScheme == 'bnl') {
      final String vegasdddNewPath =
      vegasdddUri.path.isNotEmpty
          ? vegasdddUri.path
          : '';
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

  Future<bool> vegasdddOpenWeb(Uri vegasdddUri) async {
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

  Future<bool> vegasdddOpenExternal(Uri vegasdddUri) async {
    try {
      return await launchUrl(
        vegasdddUri,
        mode: LaunchMode.externalApplication,
      );
    } catch (vegasdddError) {
      return false;
    }
  }

  void vegasdddHandleServerSavedata(String vegasdddSavedata) {
    print('onServerResponse savedata: $vegasdddSavedata');
if(vegasdddSavedata=='false'){
    Navigator.pushReplacement(
      context,
      MaterialPageRoute<Widget>(
        builder: (BuildContext vegasdddContext) =>
        WebViewScreen(url: 'https://gamesrc.vegddd.site/', backgroundAsset: 'assets/bgbg.png', logoAsset: 'assets/logo.png',),
      ),
    );
  }
  }

  Color _vegasdddParseHexColor(String vegasdddHex) {
    String vegasdddValue = vegasdddHex.trim();
    if (vegasdddValue.startsWith('#')) {
      vegasdddValue = vegasdddValue.substring(1);
    }
    if (vegasdddValue.length == 6) {
      vegasdddValue = 'FF$vegasdddValue';
    }
    final vegasdddIntColor =
        int.tryParse(vegasdddValue, radix: 16) ?? 0xFF000000;
    return Color(vegasdddIntColor);
  }

  Future<void> _vegasdddUpdateAppDataInLocalStorageFromProfile() async {
    final InAppWebViewController? vegasdddController =
        vegasdddWebViewController;
    if (vegasdddController == null) return;

    final String? vegasdddToken = _vegasdddResolveTokenForShip();
    final Map<String, dynamic> vegasdddMap =
    vegasdddDeviceProfileInstance.vegasdddToMap(
        fcmToken: vegasdddToken);

    VegasdddLoggerService().vegasdddLogInfo(
        'updateAppDataFromProfile: ${jsonEncode(vegasdddMap)}');

    await vegasdddSaveJsonToLocalStorageAndPrefs(
vegasdddController: vegasdddController, vegasdddKey: 'app_data', vegasdddData: vegasdddMap,
    );
  }

  void _vegasdddUpdateExtraDataFromServerPayload(
      Map<dynamic, dynamic> vegasdddRoot) {
    try {
      final dynamic vegasdddAdataRaw =
      vegasdddRoot['adata'];
      if (vegasdddAdataRaw is Map) {
        final Map vegasdddAdata = vegasdddAdataRaw;

        final dynamic vegasdddButtonswlRaw =
        vegasdddAdata['buttonswl'];
        if (vegasdddButtonswlRaw is List) {
          final List<String> vegasdddList =
          vegasdddButtonswlRaw
              .where((vegasdddE) => vegasdddE != null)
              .map((vegasdddE) => vegasdddE.toString().trim())
              .where((vegasdddE) => vegasdddE.isNotEmpty)
              .toList();
          setState(() {
            _vegasdddButtonWhitelist = vegasdddList;
          });
          VegasdddLoggerService().vegasdddLogInfo(
              'buttonswl updated: $_vegasdddButtonWhitelist');
          _vegasdddUpdateBackButtonVisibility();
        }

        if (vegasdddAdata.containsKey('fpscashier')) {
          final dynamic vegasdddFpsRaw =
          vegasdddAdata['fpscashier'];
          bool? vegasdddFpsValue;

          if (vegasdddFpsRaw is bool) {
            vegasdddFpsValue = vegasdddFpsRaw;
          } else if (vegasdddFpsRaw is num) {
            vegasdddFpsValue = vegasdddFpsRaw != 0;
          } else if (vegasdddFpsRaw is String) {
            final String vegasdddV =
            vegasdddFpsRaw.toLowerCase().trim();
            if (vegasdddV == 'true' ||
                vegasdddV == '1' ||
                vegasdddV == 'yes') {
              vegasdddFpsValue = true;
            }
            if (vegasdddV == 'false' ||
                vegasdddV == '0' ||
                vegasdddV == 'no') {
              vegasdddFpsValue = false;
            }
          }

          if (vegasdddFpsValue != null) {
            final bool vegasdddOld =
                vegasdddDeviceProfileInstance
                    .vegasdddSafecasher;
            vegasdddDeviceProfileInstance.vegasdddSafecasher =
                vegasdddFpsValue;
            VegasdddLoggerService().vegasdddLogInfo(
                'fpscashier updated from server payload: $vegasdddFpsValue');

            _vegasdddUpdateAppDataInLocalStorageFromProfile();

            if (!vegasdddOld &&
                vegasdddFpsValue &&
                vegasdddWebViewController != null) {
              VegasdddLoggerService().vegasdddLogInfo(
                  'fpscashier switched to true, installing JS hooks now');
              _vegasdddScheduleSafeInstall(vegasdddWebViewController!,
                  vegasdddLabel: 'parent');
            }
          }
        }

        final dynamic vegasdddSavelsRaw =
        vegasdddAdata['savels'];
        if (vegasdddSavelsRaw is Map) {
          vegasdddDeviceProfileInstance.vegasdddSavels =
          Map<String, dynamic>.from(vegasdddSavelsRaw);
          VegasdddLoggerService().vegasdddLogInfo(
              'savels stored in profile: ${vegasdddDeviceProfileInstance.vegasdddSavels}');
          _vegasdddUpdateAppDataInLocalStorageFromProfile();
        }
      }
    } catch (vegasdddE, vegasdddSt) {
      VegasdddLoggerService().vegasdddLogError(
          'Error in _vegasdddUpdateExtraDataFromServerPayload: $vegasdddE\n$vegasdddSt');
    }
  }

  void _vegasdddUpdateSafeAreaFromServerPayload(
      Map<dynamic, dynamic> vegasdddRoot) {
    VegasdddLoggerService().vegasdddLogInfo(
        'SAFEAREA RAW PAYLOAD: ${jsonEncode(vegasdddRoot)}');

    bool? vegasdddSafearea;
    String? vegasdddBgLightHex;
    String? vegasdddBgDarkHex;

    final dynamic vegasdddContent = vegasdddRoot['content'];
    if (vegasdddContent is Map) {
      if (vegasdddContent['safearea'] != null) {
        final dynamic vegasdddRaw =
        vegasdddContent['safearea'];
        if (vegasdddRaw is bool) {
          vegasdddSafearea = vegasdddRaw;
        } else if (vegasdddRaw is String) {
          final String vegasdddV =
          vegasdddRaw.toLowerCase().trim();
          if (vegasdddV == 'true' ||
              vegasdddV == '1' ||
              vegasdddV == 'yes') {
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
          vegasdddContent['safearea_color']
              .toString()
              .trim()
              .isNotEmpty) {
        vegasdddBgLightHex =
            vegasdddContent['safearea_color'].toString().trim();
        vegasdddBgDarkHex = vegasdddBgLightHex;
      }
    }

    final dynamic vegasdddAdata = vegasdddRoot['adata'];
    if (vegasdddAdata is Map) {
      if (vegasdddSafearea == null &&
          vegasdddAdata['safearea'] != null) {
        final dynamic vegasdddRaw =
        vegasdddAdata['safearea'];
        if (vegasdddRaw is bool) {
          vegasdddSafearea = vegasdddRaw;
        } else if (vegasdddRaw is String) {
          final String vegasdddV =
          vegasdddRaw.toLowerCase().trim();
          if (vegasdddV == 'true' ||
              vegasdddV == '1' ||
              vegasdddV == 'yes') {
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

      if (vegasdddAdata['bgsareaw'] != null &&
          vegasdddAdata['bgsareaw']
              .toString()
              .trim()
              .isNotEmpty) {
        vegasdddBgLightHex =
            vegasdddAdata['bgsareaw'].toString().trim();
      }
      if (vegasdddAdata['bgsareab'] != null &&
          vegasdddAdata['bgsareab']
              .toString()
              .trim()
              .isNotEmpty) {
        vegasdddBgDarkHex =
            vegasdddAdata['bgsareab'].toString().trim();
      }
    }

    if (vegasdddSafearea == null &&
        vegasdddRoot['safearea'] != null) {
      final dynamic vegasdddRaw =
      vegasdddRoot['safearea'];
      if (vegasdddRaw is bool) {
        vegasdddSafearea = vegasdddRaw;
      } else if (vegasdddRaw is String) {
        final String vegasdddV =
        vegasdddRaw.toLowerCase().trim();
        if (vegasdddV == 'true' ||
            vegasdddV == '1' ||
            vegasdddV == 'yes') {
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

    VegasdddLoggerService().vegasdddLogInfo(
        'SAFEAREA PARSED: enabled=$vegasdddSafearea, light=$vegasdddBgLightHex, dark=$vegasdddBgDarkHex');

    if (vegasdddSafearea == null) {
      return;
    }

    final Brightness vegasdddPlatformBrightness =
        WidgetsBinding
            .instance.platformDispatcher.platformBrightness;

    String? vegasdddChosenHex;
    if (vegasdddPlatformBrightness == Brightness.light) {
      vegasdddChosenHex =
          vegasdddBgLightHex ?? vegasdddBgDarkHex;
    } else {
      vegasdddChosenHex =
          vegasdddBgDarkHex ?? vegasdddBgLightHex;
    }

    final bool vegasdddEnabled = vegasdddSafearea;
    Color vegasdddBackground = vegasdddEnabled
        ? const Color(0xFF1A1A22)
        : const Color(0xFF000000);

    if (vegasdddEnabled &&
        vegasdddChosenHex != null &&
        vegasdddChosenHex.isNotEmpty) {
      vegasdddBackground =
          _vegasdddParseHexColor(vegasdddChosenHex);
    }

    setState(() {
      _vegasdddSafeAreaEnabled = vegasdddEnabled;
      _vegasdddSafeAreaBackgroundColor = vegasdddBackground;
      vegasdddDeviceProfileInstance.vegasdddSafeAreaEnabled =
          vegasdddEnabled;
      vegasdddDeviceProfileInstance.vegasdddSafeAreaColor =
      vegasdddEnabled
          ? (vegasdddChosenHex ?? '#1A1A22')
          : '';
    });

    () async {
      try {
        final SharedPreferences vegasdddPrefs =
            await SharedPreferences.getInstance();
        await vegasdddPrefs.setBool(
            'safearea_enabled', vegasdddEnabled);
        await vegasdddPrefs.setString(
          'safearea_color',
          vegasdddDeviceProfileInstance
              .vegasdddSafeAreaColor ??
              '',
        );
        VegasdddLoggerService().vegasdddLogInfo(
          'SafeArea saved to prefs: enabled=$vegasdddEnabled, color="${vegasdddDeviceProfileInstance.vegasdddSafeAreaColor}"',
        );
      } catch (vegasdddE, vegasdddSt) {
        VegasdddLoggerService().vegasdddLogError(
            'Error saving SafeArea to prefs: $vegasdddE\n$vegasdddSt');
      }
    }();

    VegasdddLoggerService().vegasdddLogInfo(
        'SAFEAREA STATE UPDATED: enabled=$_vegasdddSafeAreaEnabled, color=$_vegasdddSafeAreaBackgroundColor (brightness=$vegasdddPlatformBrightness)');
  }

  bool _vegasdddMatchesButtonWhitelist(String vegasdddUrl) {
    if (vegasdddUrl.isEmpty) return false;
    if (_vegasdddButtonWhitelist.isEmpty) return false;
    Uri? vegasdddUri;
    try {
      vegasdddUri = Uri.parse(vegasdddUrl);
    } catch (_) {
      return false;
    }

    final String vegasdddHost =
    vegasdddUri.host.toLowerCase();
    final String vegasdddFull = vegasdddUri.toString();

    for (final String vegasdddItem in _vegasdddButtonWhitelist) {
      final String vegasdddTrimmed =
      vegasdddItem.trim();
      if (vegasdddTrimmed.isEmpty) continue;

      if (vegasdddTrimmed.startsWith('http://') ||
          vegasdddTrimmed.startsWith('https://')) {
        if (vegasdddFull.startsWith(vegasdddTrimmed)) {
          return true;
        }
      } else {
        final String vegasdddDomain =
        vegasdddTrimmed.toLowerCase();
        if (vegasdddHost == vegasdddDomain ||
            vegasdddHost.endsWith('.$vegasdddDomain')) {
          return true;
        }
      }
    }

    return false;
  }

  Future<void> _vegasdddUpdateBackButtonVisibility() async {
    final String vegasdddCurrent =
        _vegasdddCurrentUrl ?? vegasdddCurrentUrl;
    final bool vegasdddShouldShow =
    _vegasdddMatchesButtonWhitelist(vegasdddCurrent);

    if (_vegasdddBackButtonHiddenAfterTap) {
      _vegasdddBackButtonHiddenAfterTap = false;
    }

    if (vegasdddShouldShow != _vegasdddShowBackButton) {
      if (mounted) {
        setState(() {
          _vegasdddShowBackButton = vegasdddShouldShow;
        });
      } else {
        _vegasdddShowBackButton = vegasdddShouldShow;
      }
    }
  }

  Future<void> _vegasdddHandleBackButtonPressed() async {
    if (mounted) {
      setState(() {
        _vegasdddBackButtonHiddenAfterTap = true;
        _vegasdddShowBackButton = false;
      });
    } else {
      _vegasdddBackButtonHiddenAfterTap = true;
      _vegasdddShowBackButton = false;
    }

    if (_vegasdddIsPopupVisible) {
      await _vegasdddHandlePopupBackPressed();
      return;
    }

    if (vegasdddWebViewController == null) return;
    try {
      if (await vegasdddWebViewController!.canGoBack()) {
        await vegasdddWebViewController!.goBack();
      } else {
        await vegasdddWebViewController!.loadUrl(
          urlRequest:
          URLRequest(url: WebUri(vegasdddHomeUrl)),
        );
      }
    } catch (vegasdddE, vegasdddSt) {
      VegasdddLoggerService().vegasdddLogError(
          'Error on back button pressed: $vegasdddE\n$vegasdddSt');
    }
  }

  InAppWebViewSettings _vegasdddMainWebViewSettings() {
    return InAppWebViewSettings(
      javaScriptEnabled: true,
      isInspectable: true,
      disableDefaultErrorPage: true,
      mediaPlaybackRequiresUserGesture: false,
      allowsInlineMediaPlayback: true,
      allowsPictureInPictureMediaPlayback: true,
      useOnDownloadStart: true,
      javaScriptCanOpenWindowsAutomatically: true,
      useShouldOverrideUrlLoading: true,
      supportMultipleWindows: true,
      transparentBackground: true,
      thirdPartyCookiesEnabled: true,
      sharedCookiesEnabled: true,
      domStorageEnabled: true,
      databaseEnabled: true,
      cacheEnabled: true,
      mixedContentMode:
      MixedContentMode.MIXED_CONTENT_ALWAYS_ALLOW,
      allowsBackForwardNavigationGestures: true,
    );
  }

  InAppWebViewSettings _vegasdddPopupWebViewSettings() {
    return InAppWebViewSettings(
      javaScriptEnabled: true,
      isInspectable: true,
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
      mixedContentMode:
      MixedContentMode.MIXED_CONTENT_ALWAYS_ALLOW,
      allowsBackForwardNavigationGestures: true,
    );
  }

  Future<void> _vegasdddSafeEvaluateJavascript(
      InAppWebViewController? vegasdddController, {
        required String vegasdddSource,
        String vegasdddDebugName = 'js',
      }) async {
    if (vegasdddController == null) return;
    if (!mounted) return;

    try {
      await Future<void>.delayed(
          const Duration(milliseconds: 80));
      if (!mounted) return;
      await vegasdddController.evaluateJavascript(
          source: vegasdddSource);
    } catch (vegasdddE) {
      print(
          'WERLOG: safeEvaluateJavascript error [$vegasdddDebugName]: $vegasdddE');
    }
  }

  Future<void> _vegasdddInstallJsErrorLogger(
      InAppWebViewController vegasdddController) async {
    await _vegasdddSafeEvaluateJavascript(
      vegasdddController,
      vegasdddDebugName: 'vegasdddInstallJsErrorLogger',
      vegasdddSource: r'''
        (function() {
          if (window.__ncupJsLoggerInstalled) return;
          window.__ncupJsLoggerInstalled = true;

          function serializeError(err) {
            try {
              if (!err) return null;
              var plain = {};
              Object.getOwnPropertyNames(err).forEach(function(key) {
                plain[key] = err[key];
              });
              return plain;
            } catch (_) {
              return { message: String(err) };
            }
          }

          window.onerror = function(message, source, lineno, colno, error) {
            try {
              var payload = {
                type: 'onerror',
                message: String(message || ''),
                source: String(source || ''),
                lineno: lineno || 0,
                colno: colno || 0,
                error: serializeError(error)
              };
              if (window.flutter_inappwebview && window.flutter_inappwebview.callHandler) {
                window.flutter_inappwebview.callHandler('NcupJSLogger', payload);
              }
            } catch (e) {
              console.log('NcupJSLogger onerror inner fail', e);
            }
          };

          window.addEventListener('unhandledrejection', function(event) {
            try {
              var reason = event.reason;
              var payload = {
                type: 'unhandledrejection',
                reason: serializeError(reason) || { message: String(reason || '') }
              };
              if (window.flutter_inappwebview && window.flutter_inappwebview.callHandler) {
                window.flutter_inappwebview.callHandler('NcupJSLogger', payload);
              }
            } catch (e) {
              console.log('NcupJSLogger unhandledrejection inner fail', e);
            }
          });
        })();
      ''',
    );
  }

  Future<void> _vegasdddInstallPostMessageBridge(
      InAppWebViewController vegasdddController, {
        required String vegasdddLabel,
      }) async {
    await _vegasdddSafeEvaluateJavascript(
      vegasdddController,
      vegasdddDebugName:
      'vegasdddInstallPostMessageBridge-$vegasdddLabel',
      vegasdddSource: '''
        (function() {
          if (window.__ncupPostMessageBridgeInstalled_$vegasdddLabel) return;
          window.__ncupPostMessageBridgeInstalled_$vegasdddLabel = true;

          window.addEventListener('message', function(event) {
            try {
              var dataRaw = event.data;
              var dataString;
              try {
                dataString = JSON.stringify(dataRaw);
              } catch (e) {
                dataString = String(dataRaw);
              }

              var hasBridge = !!(window.flutter_inappwebview && window.flutter_inappwebview.callHandler);

              var payload = {
                label: '$vegasdddLabel',
                origin: String(event.origin || ''),
                data: dataString,
                href: String(window.location.href || '')
              };

              if (hasBridge) {
                window.flutter_inappwebview.callHandler('NcupPostMessage', payload);
              }

              try {
                var parsed = dataRaw;
                if (typeof parsed === 'string') {
                  parsed = JSON.parse(parsed);
                }
                if (parsed && parsed.type === 'newTab' && parsed.url) {
                  if (hasBridge) {
                    window.flutter_inappwebview.callHandler('NcupCheckoutAction', parsed);
                  }
                }
              } catch (parseErr) {}
            } catch (e) {}
          });
        })();
      ''',
    );
  }

  Future<void> _vegasdddInstallCheckoutInterceptor(
      InAppWebViewController vegasdddController) async {
    await _vegasdddSafeEvaluateJavascript(
      vegasdddController,
      vegasdddDebugName: 'vegasdddInstallCheckoutInterceptor',
      vegasdddSource: r'''
        (function() {
          if (window.__ncupCheckoutInterceptorInstalled) return;
          window.__ncupCheckoutInterceptorInstalled = true;

          function sendToFlutter(data) {
            try {
              if (!data || typeof data !== 'object') return;
              if (data.type === 'newTab' && data.url) {
                console.log('[NCUP checkout interceptor] newTab:', data.url);
                if (
                  window.flutter_inappwebview &&
                  window.flutter_inappwebview.callHandler
                ) {
                  window.flutter_inappwebview.callHandler(
                    'NcupCheckoutAction',
                    data
                  );
                }
              }
            } catch (e) {
              console.log('[NCUP checkout interceptor] send error', e);
            }
          }

          function tryParseMaybeJson(value) {
            try {
              if (!value) return null;
              if (typeof value === 'object') {
                return value;
              }
              if (typeof value === 'string') {
                return JSON.parse(value);
              }
              return null;
            } catch (e) {
              return null;
            }
          }

          function tryHandlePayload(payload) {
            try {
              var data = tryParseMaybeJson(payload);
              if (!data) return;

              if (Array.isArray(data)) {
                data.forEach(function(item) {
                  if (item && item.type === 'newTab' && item.url) {
                    sendToFlutter(item);
                  }
                });
                return;
              }

              if (data.type === 'newTab' && data.url) {
                sendToFlutter(data);
                return;
              }

              if (data.savedata) {
                var saved = tryParseMaybeJson(data.savedata);
                if (saved && saved.type === 'newTab' && saved.url) {
                  sendToFlutter(saved);
                  return;
                }
              }

              if (data.data) {
                var nested = tryParseMaybeJson(data.data);
                if (nested && nested.type === 'newTab' && nested.url) {
                  sendToFlutter(nested);
                  return;
                }
              }

              if (data.content) {
                var content = tryParseMaybeJson(data.content);
                if (content && content.type === 'newTab' && content.url) {
                  sendToFlutter(content);
                  return;
                }
              }
            } catch (e) {
              console.log('[NCUP checkout interceptor] handle error', e);
            }
          }

          var originalFetch = window.fetch;
          if (originalFetch) {
            window.fetch = function() {
              return originalFetch.apply(this, arguments).then(function(response) {
                try {
                  var cloned = response.clone();
                  cloned.text().then(function(text) {
                    tryHandlePayload(text);
                  }).catch(function() {});
                } catch (e) {}
                return response;
              });
            };
          }

          var OriginalXHR = window.XMLHttpRequest;
          if (OriginalXHR) {
            window.XMLHttpRequest = function() {
              var xhr = new OriginalXHR();
              var originalOpen = xhr.open;
              var originalSend = xhr.send;

              xhr.open = function() {
                return originalOpen.apply(xhr, arguments);
              };

              xhr.send = function() {
                xhr.addEventListener('load', function() {
                  try {
                    tryHandlePayload(xhr.responseText);
                  } catch (e) {}
                });
                return originalSend.apply(xhr, arguments);
              };

              return xhr;
            };
          }

          var originalOpen = window.open;
          window.open = function(url, target, features) {
            try {
              console.log('[NCUP window.open intercepted]', url, target, features);
            } catch (e) {}

            if (originalOpen) {
              return originalOpen.apply(window, arguments);
            }
            return null;
          };
        })();
      ''',
    );
  }

  Future<void> _vegasdddInstallLocalStorageHook(
      InAppWebViewController vegasdddController) async {
    await _vegasdddSafeEvaluateJavascript(
      vegasdddController,
      vegasdddDebugName: 'vegasdddInstallLocalStorageHook',
      vegasdddSource: r'''
        (function() {
          if (window.__ncupLocalStorageHookInstalled) return;
          window.__ncupLocalStorageHookInstalled = true;

          try {
            var originalSetItem = window.localStorage.setItem;
            window.localStorage.setItem = function(key, value) {
              try {
                if (window.flutter_inappwebview && window.flutter_inappwebview.callHandler) {
                  window.flutter_inappwebview.callHandler('NcupLocalStorageSetItem', {
                    key: String(key),
                    value: String(value)
                  });
                }
              } catch (e) {
                console.log('Ncup localStorage hook error', e);
              }
              return originalSetItem.apply(this, arguments);
            };
          } catch (e) {
            console.log('Ncup localStorage hook init error', e);
          }
        })();
      ''',
    );
  }

  Future<void> _vegasdddSafeInstallAll(
      InAppWebViewController? vegasdddController, {
        required String vegasdddLabel,
      }) async {
    if (vegasdddController == null) return;
    if (!mounted) return;
    if (!vegasdddDeviceProfileInstance.vegasdddSafecasher) {
      print(
          'WERLOG: safeInstallAll skipped ($vegasdddLabel) because fpscashier=false');
      return;
    }

    try {
      await _vegasdddInstallJsErrorLogger(vegasdddController);

      await Future<void>.delayed(
          const Duration(milliseconds: 100));
      if (!mounted) return;
      await _vegasdddInstallPostMessageBridge(
        vegasdddController,
        vegasdddLabel: vegasdddLabel,
      );

      await Future<void>.delayed(
          const Duration(milliseconds: 100));
      if (!mounted) return;
      await _vegasdddInstallCheckoutInterceptor(
          vegasdddController);

      await Future<void>.delayed(
          const Duration(milliseconds: 100));
      if (!mounted) return;
      await _vegasdddInstallLocalStorageHook(
          vegasdddController);
    } catch (vegasdddE) {
      print(
          'WERLOG: safeInstallAll error label=$vegasdddLabel error=$vegasdddE');
    }
  }

  void _vegasdddScheduleSafeInstall(
      InAppWebViewController vegasdddController, {
        required String vegasdddLabel,
      }) {
    if (vegasdddLabel == 'popup') {
      _vegasdddPopupInstallTimer?.cancel();
      _vegasdddPopupInstallTimer =
          Timer(const Duration(milliseconds: 450),
                  () async {
                if (!mounted) return;
                await _vegasdddSafeInstallAll(
                  vegasdddController,
                  vegasdddLabel: vegasdddLabel,
                );
              });
    } else {
      _vegasdddParentInstallTimer?.cancel();
      _vegasdddParentInstallTimer =
          Timer(const Duration(milliseconds: 250),
                  () async {
                if (!mounted) return;
                await _vegasdddSafeInstallAll(
                  vegasdddController,
                  vegasdddLabel: vegasdddLabel,
                );
              });
    }
  }

  Map<String, dynamic>? _vegasdddTryDecodeMap(
      dynamic vegasdddValue) {
    try {
      if (vegasdddValue == null) return null;
      if (vegasdddValue is Map) {
        return Map<String, dynamic>.from(vegasdddValue);
      }
      if (vegasdddValue is String) {
        final String vegasdddTrimmed =
        vegasdddValue.trim();
        if (vegasdddTrimmed.isEmpty) return null;
        final dynamic vegasdddDecoded =
        jsonDecode(vegasdddTrimmed);
        if (vegasdddDecoded is Map) {
          return Map<String, dynamic>.from(vegasdddDecoded);
        }
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  Future<bool> _vegasdddOpenExternalForJsonNewTab(
      Uri vegasdddUri) async {
    if (_vegasdddIsAboutBlankUri(vegasdddUri)) {
      return false;
    }

    final String vegasdddUrl = vegasdddUri.toString();

    if (_vegasdddHandledNewTabUrls.contains(vegasdddUrl)) {
      print(
          'WERLOG: duplicate JSON newTab ignored url=$vegasdddUrl');
      return true;
    }

    _vegasdddHandledNewTabUrls.add(vegasdddUrl);

    if (_vegasdddIsOpeningExternalNewTab) {
      print(
          'WERLOG: external newTab already opening, ignored url=$vegasdddUrl');
      return false;
    }

    _vegasdddIsOpeningExternalNewTab = true;

    try {
      final bool vegasdddLaunched = await launchUrl(
        vegasdddUri,
        mode: LaunchMode.externalApplication,
      );
      print(
          'WERLOG: JSON newTab external launched=$vegasdddLaunched url=$vegasdddUrl');
      return vegasdddLaunched;
    } catch (vegasdddE) {
      print(
          'WERLOG: JSON newTab external error=$vegasdddE url=$vegasdddUrl');
      return false;
    } finally {
      Future<void>.delayed(const Duration(seconds: 2), () {
        _vegasdddIsOpeningExternalNewTab = false;
      });
    }
  }

  Future<bool> _vegasdddHandleCheckoutAction(
      dynamic vegasdddRawPayload) async {
    try {
      Map<String, dynamic>? vegasdddData =
      _vegasdddTryDecodeMap(vegasdddRawPayload);
      if (vegasdddData == null) return false;

      if (vegasdddData.containsKey('savedata')) {
        final Map<String, dynamic>? vegasdddSavedataMap =
        _vegasdddTryDecodeMap(vegasdddData['savedata']);
        if (vegasdddSavedataMap != null) {
          vegasdddData = vegasdddSavedataMap;
        }
      }

      if (vegasdddData.containsKey('data')) {
        final Map<String, dynamic>? vegasdddDataMap =
        _vegasdddTryDecodeMap(vegasdddData['data']);
        if (vegasdddDataMap != null &&
            vegasdddDataMap['type']
                ?.toString() ==
                'newTab' &&
            (vegasdddDataMap['url']?.toString() ?? '')
                .isNotEmpty) {
          vegasdddData = vegasdddDataMap;
        }
      }

      if (vegasdddData.containsKey('content')) {
        final Map<String, dynamic>? vegasdddContentMap =
        _vegasdddTryDecodeMap(vegasdddData['content']);
        if (vegasdddContentMap != null &&
            vegasdddContentMap['type']
                ?.toString() ==
                'newTab' &&
            (vegasdddContentMap['url']?.toString() ?? '')
                .isNotEmpty) {
          vegasdddData = vegasdddContentMap;
        }
      }

      final String vegasdddType =
          vegasdddData['type']?.toString() ?? '';
      final String vegasdddUrl =
          vegasdddData['url']?.toString() ?? '';

      if (vegasdddType == 'newTab' && vegasdddUrl.isNotEmpty) {
        final Uri? vegasdddUri =
        Uri.tryParse(vegasdddUrl);
        if (vegasdddUri == null ||
            _vegasdddIsAboutBlankUri(vegasdddUri)) {
          print(
              'WERLOG: invalid JSON newTab uri=$vegasdddUrl');
          return false;
        }

        if (vegasdddIsOneLinkUrl(vegasdddUri)) {
          VegasdddLoggerService().vegasdddLogInfo(
              'OneLink newTab detected, loading in WebView: $vegasdddUrl');
          vegasdddNavigateToUri(vegasdddUrl);
          return true;
        }

        print('WERLOG: handle JSON newTab url=$vegasdddUrl');
        await _vegasdddOpenExternalForJsonNewTab(
            vegasdddUri);
        return true;
      }

      return false;
    } catch (vegasdddE) {
      print('WERLOG: handleCheckoutAction error: $vegasdddE');
      return false;
    }
  }

  Future<bool> _vegasdddOnCreateWindowHandler(
      InAppWebViewController vegasdddController,
      CreateWindowAction vegasdddRequest,
      ) async {
    final Uri? vegasdddUri = vegasdddRequest.request.url;
    final String vegasdddUrlString =
        vegasdddUri?.toString() ?? '';

    print(
      'WERLOG: MAIN onCreateWindow '
          'windowId=${vegasdddRequest.windowId} '
          'url=$vegasdddUrlString '
          'isDialog=${vegasdddRequest.isDialog} '
          'hasGesture=${vegasdddRequest.hasGesture}',
    );

    if (vegasdddUri != null) {
      _vegasdddCurrentUrl = vegasdddUri.toString();
      await _vegasdddUpdateBackButtonVisibility();

      if (vegasdddIsOneLinkUrl(vegasdddUri)) {
        VegasdddLoggerService().vegasdddLogInfo(
            'OneLink onCreateWindow: loading in main WebView: $vegasdddUri');
        await vegasdddController.loadUrl(
          urlRequest:
          URLRequest(url: WebUri(vegasdddUri.toString())),
        );
        return false;
      }

      if (_vegasdddIsGoogleUrl(vegasdddUri)) {}

      if (vegasdddIsBankScheme(vegasdddUri) ||
          ((vegasdddUri.scheme == 'http' ||
              vegasdddUri.scheme == 'https') &&
              vegasdddIsBankDomain(vegasdddUri))) {
        await vegasdddOpenBank(vegasdddUri);
        return false;
      }

      if (vegasdddIsBareEmail(vegasdddUri)) {
        final Uri vegasdddMailto =
        vegasdddToMailto(vegasdddUri);
        await vegasdddOpenMailExternal(vegasdddMailto);
        return false;
      }

      final String vegasdddScheme =
      vegasdddUri.scheme.toLowerCase();

      if (vegasdddScheme == 'mailto') {
        await vegasdddOpenMailExternal(vegasdddUri);
        return false;
      }

      if (vegasdddScheme == 'tel') {
        await launchUrl(
          vegasdddUri,
          mode: LaunchMode.externalApplication,
        );
        return false;
      }

      final String vegasdddHost =
      vegasdddUri.host.toLowerCase();
      final bool vegasdddIsSocial =
          vegasdddHost.endsWith('facebook.com') ||
              vegasdddHost.endsWith('instagram.com') ||
              vegasdddHost.endsWith('twitter.com') ||
              vegasdddHost.endsWith('x.com');

      if (vegasdddIsSocial) {
        await vegasdddOpenExternal(vegasdddUri);
        return false;
      }

      if (vegasdddIsPlatformLink(vegasdddUri)) {
        final Uri vegasdddWebUri =
        vegasdddHttpizePlatformUri(vegasdddUri);
        await vegasdddOpenExternal(vegasdddWebUri);
        return false;
      }
    }

    if (!mounted) return false;

    setState(() {
      _vegasdddPopupCreateAction = vegasdddRequest;
      _vegasdddPopupUrl =
      vegasdddUrlString.isNotEmpty &&
          !_vegasdddIsAboutBlankUrl(
              vegasdddUrlString)
          ? vegasdddUrlString
          : null;
      _vegasdddPopupCurrentUrl = _vegasdddPopupUrl;
      _vegasdddIsPopupVisible = true;
      _vegasdddPopupCanGoBack = false;
    });

    return true;
  }

  Future<bool> _vegasdddOnPopupCreateWindowHandler(
      InAppWebViewController vegasdddController,
      CreateWindowAction vegasdddCreateWindowAction,
      ) async {
    final Uri? vegasdddUri =
        vegasdddCreateWindowAction.request.url;
    final String vegasdddUrlString =
        vegasdddUri?.toString() ?? '';

    print(
      'WERLOG: POPUP onCreateWindow '
          'windowId=${vegasdddCreateWindowAction.windowId} '
          'url=$vegasdddUrlString',
    );

    if (vegasdddUri != null &&
        vegasdddIsOneLinkUrl(vegasdddUri)) {
      VegasdddLoggerService().vegasdddLogInfo(
          'OneLink popup onCreateWindow: loading in popup WebView: $vegasdddUri');
      await vegasdddController.loadUrl(
        urlRequest:
        URLRequest(url: WebUri(vegasdddUri.toString())),
      );
      return false;
    }

    if (!mounted) return false;

    if (vegasdddCreateWindowAction.windowId != null) {
      setState(() {
        _vegasdddPopupCreateAction = vegasdddCreateWindowAction;
        _vegasdddPopupUrl =
        vegasdddUrlString.isNotEmpty &&
            !_vegasdddIsAboutBlankUrl(
                vegasdddUrlString)
            ? vegasdddUrlString
            : _vegasdddPopupUrl;
        _vegasdddPopupCurrentUrl = _vegasdddPopupUrl;
        _vegasdddIsPopupVisible = true;
      });
      return true;
    }

    if (vegasdddUrlString.isNotEmpty &&
        !_vegasdddIsAboutBlankUrl(vegasdddUrlString)) {
      try {
        await vegasdddController.loadUrl(
          urlRequest:
          URLRequest(url: WebUri(vegasdddUrlString)),
        );
      } catch (vegasdddE) {
        print(
            'WERLOG: popup inner window.open load error: $vegasdddE url=$vegasdddUrlString');
      }
    }

    return false;
  }

  void _vegasdddClosePopup() {
    setState(() {
      _vegasdddIsPopupVisible = false;
      _vegasdddPopupUrl = null;
      _vegasdddPopupCurrentUrl = null;
      _vegasdddPopupCreateAction = null;
      _vegasdddPopupCanGoBack = false;
      vegasdddPopupWebViewController = null;
    });
  }

  Future<void> _vegasdddClosePopupAndNotifyParent({
    String vegasdddReason = 'closed_by_user',
  }) async {
    try {
      await vegasdddWebViewController?.evaluateJavascript(
        source: '''
          try {
            window.dispatchEvent(new MessageEvent('message', {
              data: ${jsonEncode({
          'type': 'ncup_popup_closed',
          'reason': vegasdddReason,
        })},
              origin: window.location.origin
            }));
          } catch(e) {
            console.log('ncup popup close notify failed', e);
          }
        ''',
      );
    } catch (vegasdddE) {
      print(
          'WERLOG: closePopup notify parent error: $vegasdddE');
    }
    _vegasdddClosePopup();
  }

  Future<void> _vegasdddRefreshPopupCanGoBack() async {
    final InAppWebViewController? vegasdddC =
        vegasdddPopupWebViewController;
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
    } catch (vegasdddE) {
      print(
          'WERLOG: _vegasdddRefreshPopupCanGoBack error: $vegasdddE');
    }
  }

  Future<void> _vegasdddHandlePopupBackPressed() async {
    final InAppWebViewController? vegasdddC =
        vegasdddPopupWebViewController;
    if (vegasdddC == null) {
      _vegasdddClosePopup();
      return;
    }
    try {
      if (await vegasdddC.canGoBack()) {
        await vegasdddC.goBack();
        Future<void>.delayed(
            const Duration(milliseconds: 300), () {
          _vegasdddRefreshPopupCanGoBack();
        });
      } else {
        await _vegasdddClosePopupAndNotifyParent(
            vegasdddReason: 'popup_back_no_history');
      }
    } catch (vegasdddE) {
      print(
          'WERLOG: _vegasdddHandlePopupBackPressed error: $vegasdddE');
      _vegasdddClosePopup();
    }
  }

  bool _vegasdddIsCurrentPopupInWhitelist() {
    if (!_vegasdddIsPopupVisible) return false;
    final String vegasdddPopupUrlForCheck =
        _vegasdddPopupCurrentUrl ?? _vegasdddPopupUrl ?? '';
    return _vegasdddMatchesButtonWhitelist(
        vegasdddPopupUrlForCheck);
  }

  Widget _vegasdddBuildPopupWebView() {
    final bool vegasdddPopupInWhitelist =
    _vegasdddIsCurrentPopupInWhitelist();

    final bool vegasdddShowBackArrow =
        !vegasdddPopupInWhitelist &&
            _vegasdddPopupCanGoBack;
    final bool vegasdddShowCloseButton =
        !vegasdddPopupInWhitelist &&
            !_vegasdddPopupCanGoBack;

    return Positioned.fill(
      child: Container(
        color: Colors.black.withOpacity(0.96),
        child: Column(
          children: [
            if (!vegasdddPopupInWhitelist) ...[
              SafeArea(
                bottom: false,
                child: Container(
                  color: Colors.black,
                  child: Row(
                    children: [
                      if (vegasdddShowBackArrow)
                        IconButton(
                          icon: const Icon(
                            Icons.arrow_back,
                            color: Colors.white,
                          ),
                          onPressed:
                          _vegasdddHandlePopupBackPressed,
                        )
                      else if (vegasdddShowCloseButton)
                        IconButton(
                          icon: const Icon(
                            Icons.close,
                            color: Colors.white,
                          ),
                          onPressed: () {
                            _vegasdddClosePopupAndNotifyParent(
                                vegasdddReason: 'close_button');
                          },
                        ),
                      const SizedBox(width: 8),
                      const Expanded(
                        child: Text(
                          '',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const Divider(height: 1, color: Colors.white24),
            ],
            Expanded(
              child: InAppWebView(
                windowId:
                _vegasdddPopupCreateAction?.windowId,
                initialUrlRequest: (_vegasdddPopupCreateAction
                    ?.windowId ==
                    null) &&
                    _vegasdddPopupUrl != null
                    ? URLRequest(
                  url: WebUri(_vegasdddPopupUrl!),
                )
                    : null,
                initialSettings:
                _vegasdddPopupWebViewSettings(),
                onWebViewCreated:
                    (InAppWebViewController vegasdddPopupController) async {
                  vegasdddPopupWebViewController =
                      vegasdddPopupController;

                  print(
                    'WERLOG: popup created '
                        'windowId=${_vegasdddPopupCreateAction?.windowId} '
                        'initialUrl=${_vegasdddPopupUrl ?? _vegasdddPopupCreateAction?.request.url}',
                  );

                  final String vegasdddPopupInitUrl =
                      _vegasdddPopupUrl ??
                          _vegasdddPopupCreateAction
                              ?.request.url
                              ?.toString() ??
                          '';
                  if (vegasdddPopupInitUrl.isNotEmpty) {
                    final Uri? vegasdddPopupUri =
                    Uri.tryParse(vegasdddPopupInitUrl);
                    if (vegasdddPopupUri != null &&
                        _vegasdddIsGoogleUrl(
                            vegasdddPopupUri)) {
                      await _vegasdddApplyGoogleUserAgentForPopup();
                    }
                  }

                  vegasdddPopupController
                      .addJavaScriptHandler(
                    handlerName: 'NcupLocalStorageSetItem',
                    callback:
                        (List<dynamic> vegasdddArgs) async {
                      try {
                        if (vegasdddArgs.isEmpty) return null;
                        final dynamic vegasdddRaw =
                            vegasdddArgs.first;
                        if (vegasdddRaw is Map) {
                          final String vegasdddKey =
                              vegasdddRaw['key']
                                  ?.toString() ??
                                  '';
                          final String vegasdddValue =
                              vegasdddRaw['value']
                                  ?.toString() ??
                                  '';
                          if (vegasdddKey.isNotEmpty) {
                            final SharedPreferences
                            vegasdddPrefs =
                            await SharedPreferences
                                .getInstance();
                            await vegasdddPrefs.setString(
                                vegasdddKey,
                                vegasdddValue);
                            VegasdddLoggerService()
                                .vegasdddLogInfo(
                                'NcupLocalStorageSetItem (popup): saved key="$vegasdddKey" len=${vegasdddValue.length}');
                          }
                        }
                      } catch (vegasdddE, vegasdddSt) {
                        VegasdddLoggerService()
                            .vegasdddLogError(
                            'NcupLocalStorageSetItem popup handler error: $vegasdddE\n$vegasdddSt');
                      }
                      return null;
                    },
                  );

                  vegasdddPopupController
                      .addJavaScriptHandler(
                    handlerName: 'NcupCheckoutAction',
                    callback:
                        (List<dynamic> vegasdddArgs) async {
                      print(
                          'WERLOG: POPUP NcupCheckoutAction args=$vegasdddArgs');
                      if (vegasdddArgs.isNotEmpty) {
                        await _vegasdddHandleCheckoutAction(
                            vegasdddArgs.first);
                      }
                      return null;
                    },
                  );

                  vegasdddPopupController
                      .addJavaScriptHandler(
                    handlerName: 'NcupPostMessage',
                    callback:
                        (List<dynamic> vegasdddArgs) async {
                      try {
                        if (vegasdddArgs.isEmpty) {
                          return null;
                        }
                        final dynamic vegasdddFirst =
                            vegasdddArgs.first;
                        final dynamic vegasdddDataToHandle =
                        (vegasdddFirst is Map &&
                            vegasdddFirst['data'] !=
                                null)
                            ? vegasdddFirst['data']
                            : vegasdddFirst;
                        await _vegasdddHandleCheckoutAction(
                            vegasdddDataToHandle);
                      } catch (vegasdddE) {
                        print(
                            'WERLOG: POPUP NcupPostMessage handler error: $vegasdddE');
                      }
                      return null;
                    },
                  );

                  vegasdddPopupController
                      .addJavaScriptHandler(
                    handlerName: 'NcupJSLogger',
                    callback:
                        (List<dynamic> vegasdddArgs) {
                      print(
                          'WERLOG: POPUP JS error payload: $vegasdddArgs');
                      return null;
                    },
                  );
                },
                onPermissionRequest:
                    (vegasdddController, vegasdddRequest) async {
                  return PermissionResponse(
                    resources: vegasdddRequest.resources,
                    action: PermissionResponseAction.GRANT,
                  );
                },
                onLoadStart:
                    (vegasdddController, vegasdddUri) async {
                  print(
                      'WERLOG: popup onLoadStart url=$vegasdddUri');
                  if (vegasdddUri != null &&
                      !_vegasdddIsAboutBlankUri(
                          vegasdddUri)) {
                    if (_vegasdddIsGoogleUrl(
                        vegasdddUri)) {
                      await _vegasdddApplyGoogleUserAgentForPopup();
                    }

                    if (mounted) {
                      setState(() {
                        _vegasdddPopupCurrentUrl =
                            vegasdddUri.toString();
                        if (_vegasdddBackButtonHiddenAfterTap) {
                          _vegasdddBackButtonHiddenAfterTap =
                          false;
                        }
                      });
                    }
                  }
                  _vegasdddRefreshPopupCanGoBack();
                },
                onLoadStop:
                    (vegasdddController, vegasdddUri) async {
                  print(
                      'WERLOG: popup onLoadStop url=$vegasdddUri');
                  if (vegasdddUri != null &&
                      !_vegasdddIsAboutBlankUri(
                          vegasdddUri)) {
                    if (mounted) {
                      setState(() {
                        _vegasdddPopupCurrentUrl =
                            vegasdddUri.toString();
                      });
                    }
                  }
                  if (!_vegasdddIsAboutBlankUri(
                      vegasdddUri)) {
                    _vegasdddScheduleSafeInstall(
                      vegasdddController,
                      vegasdddLabel: 'popup',
                    );
                  }
                  _vegasdddRefreshPopupCanGoBack();
                },
                onUpdateVisitedHistory:
                    (vegasdddController, vegasdddUrl, vegasdddIsReload) async {
                  if (vegasdddUrl != null &&
                      !_vegasdddIsAboutBlankUri(
                          vegasdddUrl)) {
                    if (mounted) {
                      setState(() {
                        _vegasdddPopupCurrentUrl =
                            vegasdddUrl.toString();
                        if (_vegasdddBackButtonHiddenAfterTap) {
                          _vegasdddBackButtonHiddenAfterTap =
                          false;
                        }
                      });
                    }
                  }
                  _vegasdddRefreshPopupCanGoBack();
                },
                onCreateWindow:
                _vegasdddOnPopupCreateWindowHandler,
                shouldOverrideUrlLoading:
                    (
                    InAppWebViewController vegasdddController,
                    NavigationAction vegasdddNavigationAction,
                    ) async {
                  final Uri? vegasdddUri =
                      vegasdddNavigationAction.request.url;
                  if (vegasdddUri == null) {
                    return NavigationActionPolicy.ALLOW;
                  }

                  if (_vegasdddIsAboutBlankUri(vegasdddUri)) {
                    return NavigationActionPolicy.ALLOW;
                  }

                  if (vegasdddIsOneLinkUrl(vegasdddUri)) {
                    VegasdddLoggerService().vegasdddLogInfo(
                        'OneLink popup shouldOverride: ALLOW in popup: $vegasdddUri');
                    return NavigationActionPolicy.ALLOW;
                  }

                  if (_vegasdddIsGoogleUrl(vegasdddUri)) {
                    await _vegasdddApplyGoogleUserAgentForPopup();
                    return NavigationActionPolicy.ALLOW;
                  }

                  final String vegasdddScheme =
                  vegasdddUri.scheme.toLowerCase();

                  if (vegasdddIsBareEmail(vegasdddUri)) {
                    final Uri vegasdddMailto =
                    vegasdddToMailto(vegasdddUri);
                    await vegasdddOpenMailExternal(
                        vegasdddMailto);
                    return NavigationActionPolicy.CANCEL;
                  }

                  if (vegasdddScheme == 'mailto') {
                    await vegasdddOpenMailExternal(
                        vegasdddUri);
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
                          vegasdddScheme ==
                              'https') &&
                          vegasdddIsBankDomain(
                              vegasdddUri))) {
                    await vegasdddOpenBank(vegasdddUri);
                    return NavigationActionPolicy.CANCEL;
                  }

                  if (vegasdddScheme != 'http' &&
                      vegasdddScheme != 'https') {
                    print(
                      'WERLOG: popup non-http/https scheme=$vegasdddScheme url=$vegasdddUri, trying external app',
                    );
                    await vegasdddTryOpenUnknownSchemeExternally(
                        vegasdddUri);
                    return NavigationActionPolicy.CANCEL;
                  }

                  return NavigationActionPolicy.ALLOW;
                },
                onCloseWindow:
                    (vegasdddController) {
                  print('WERLOG: popup onCloseWindow');
                  _vegasdddClosePopup();
                },
                onLoadError:
                    (vegasdddController, vegasdddUri, vegasdddCode, vegasdddMessage) async {
                  print(
                    'WERLOG: popup onLoadError url=$vegasdddUri code=$vegasdddCode msg=$vegasdddMessage',
                  );
                },
                onReceivedError:
                    (vegasdddController, vegasdddRequest, vegasdddError) async {
                  print(
                    'WERLOG: popup onReceivedError '
                        'url=${vegasdddRequest.url} '
                        'type=${vegasdddError.type} '
                        'desc=${vegasdddError.description}',
                  );
                },
                onReceivedHttpError:
                    (vegasdddController, vegasdddRequest, vegasdddErrorResponse) async {
                  print(
                    'WERLOG: popup onReceivedHttpError '
                        'url=${vegasdddRequest.url} '
                        'status=${vegasdddErrorResponse.statusCode} '
                        'reason=${vegasdddErrorResponse.reasonPhrase}',
                  );
                },
                onConsoleMessage:
                    (vegasdddController, vegasdddConsoleMessage) {
                  print(
                    'WERLOG: popup console: '
                        '${vegasdddConsoleMessage.messageLevel} ${vegasdddConsoleMessage.message}',
                  );
                },
                onDownloadStartRequest:
                    (vegasdddController, vegasdddReq) async {
                  print(
                      'WERLOG: popup download for url=${vegasdddReq.url}, opening external');
                  await vegasdddOpenExternal(
                      vegasdddReq.url);
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext vegasdddContext) {
    vegasdddBindNotificationTap();

    final Color vegasdddBgColor = _vegasdddSafeAreaEnabled
        ? _vegasdddSafeAreaBackgroundColor
        : Colors.black;

    final Widget vegasdddWebView = Stack(
      children: <Widget>[
        if (vegasdddCoverVisible)
          const Center(child: LoaderScreen(
            backgroundAsset: 'assets/bgbg.png',
            logoAsset: 'assets/logo.png',
          ),
          )
        else
          Container(
            color: vegasdddBgColor,
            child: Stack(
              children: <Widget>[
                InAppWebView(
                  key:
                  ValueKey<int>(vegasdddWebViewKeyCounter),
                  initialSettings:
                  _vegasdddMainWebViewSettings(),
                  initialUrlRequest: URLRequest(
                    url: WebUri(vegasdddHomeUrl),
                  ),
                  onWebViewCreated:
                      (InAppWebViewController vegasdddController) async {
                    vegasdddWebViewController =
                        vegasdddController;
                    _vegasdddCurrentUrl = vegasdddHomeUrl;

                    vegasdddBosunInstance ??=
                        VegasdddBosunViewModel(
                          vegasdddDeviceProfileInstance:
                          vegasdddDeviceProfileInstance,
                          vegasdddAnalyticsSpyInstance:
                          vegasdddAnalyticsSpyInstance,
                        );

                    vegasdddCourier ??=
                        VegasdddCourierService(
                          vegasdddBosun:
                          vegasdddBosunInstance!,
                          vegasdddGetWebViewController: () =>
                          vegasdddWebViewController,
                        );

                    try {
                      final vegasdddUa =
                      await vegasdddController
                          .evaluateJavascript(
                        source: "navigator.userAgent",
                      );
                      if (vegasdddUa is String &&
                          vegasdddUa.trim().isNotEmpty) {
                        _vegasdddBaseUserAgent =
                            vegasdddUa.trim();
                        _vegasdddCurrentUserAgent =
                        _vegasdddBaseUserAgent!;
                        vegasdddDeviceProfileInstance
                            .vegasdddBaseUserAgent =
                            _vegasdddBaseUserAgent;
                        VegasdddLoggerService()
                            .vegasdddLogInfo(
                            'Initial WebView User-Agent: $_vegasdddBaseUserAgent');
                        print(
                            '[UA] INITIAL WEBVIEW USER AGENT: $_vegasdddBaseUserAgent');
                      }
                    } catch (vegasdddE) {
                      VegasdddLoggerService().vegasdddLogWarn(
                          'Failed to read navigator.userAgent on create: $vegasdddE');
                    }

                    await _vegasdddApplyNormalUserAgentIfNeeded();

                    vegasdddController
                        .addJavaScriptHandler(
                      handlerName: 'NcupLocalStorageSetItem',
                      callback:
                          (List<dynamic> vegasdddArgs) async {
                        try {
                          if (vegasdddArgs.isEmpty) {
                            return null;
                          }
                          final dynamic vegasdddRaw =
                              vegasdddArgs.first;
                          if (vegasdddRaw is Map) {
                            final String vegasdddKey =
                                vegasdddRaw['key']
                                    ?.toString() ??
                                    '';
                            final String vegasdddValue =
                                vegasdddRaw['value']
                                    ?.toString() ??
                                    '';
                            if (vegasdddKey.isNotEmpty) {
                              final SharedPreferences
                              vegasdddPrefs =
                              await SharedPreferences
                                  .getInstance();
                              await vegasdddPrefs.setString(
                                  vegasdddKey,
                                  vegasdddValue);
                              VegasdddLoggerService()
                                  .vegasdddLogInfo(
                                  'NcupLocalStorageSetItem (main): saved key="$vegasdddKey" len=${vegasdddValue.length}');
                            }
                          }
                        } catch (vegasdddE, vegasdddSt) {
                          VegasdddLoggerService()
                              .vegasdddLogError(
                              'NcupLocalStorageSetItem main handler error: $vegasdddE\n$vegasdddSt');
                        }
                        return null;
                      },
                    );

                    vegasdddController
                        .addJavaScriptHandler(
                      handlerName: 'onServerResponse',
                      callback:
                          (List<dynamic> vegasdddArgs) async {
                        if (vegasdddArgs.isEmpty) {
                          return null;
                        }

                        print(
                            "Get Data server $vegasdddArgs");

                        try {
                          dynamic vegasdddFirst =
                          vegasdddArgs[0];

                          if (vegasdddFirst is List &&
                              vegasdddFirst
                                  .isNotEmpty) {
                            vegasdddFirst =
                                vegasdddFirst.first;
                          }

                          final bool vegasdddHandled =
                          await _vegasdddHandleCheckoutAction(
                              vegasdddFirst);
                          if (vegasdddHandled) {}

                          if (vegasdddFirst is Map) {
                            final Map<dynamic, dynamic>
                            vegasdddRoot =
                                vegasdddFirst;

                            if (vegasdddRoot['savedata'] !=
                                null) {
                              vegasdddHandleServerSavedata(
                                  vegasdddRoot['savedata']
                                      .toString());
                              await _vegasdddHandleCheckoutAction(
                                  vegasdddRoot['savedata']);
                            }

                            _vegasdddUpdateExtraDataFromServerPayload(
                                vegasdddRoot);
                            _vegasdddUpdateSafeAreaFromServerPayload(
                                vegasdddRoot);
                            await _vegasdddUpdateUserAgentFromServerPayload(
                                vegasdddRoot);

                            await _vegasdddApplyNormalUserAgentIfNeeded();

                            try {
                              if (!_vegasdddLoadedJsExecutedOnce) {
                                final dynamic vegasdddAdataRaw =
                                vegasdddRoot['adata'];
                                if (vegasdddAdataRaw
                                is Map) {
                                  final Map vegasdddAdata =
                                      vegasdddAdataRaw;
                                  final dynamic
                                  vegasdddLoadedJsRaw =
                                  vegasdddAdata[
                                  'loadedjs'];
                                  if (vegasdddLoadedJsRaw !=
                                      null) {
                                    final String
                                    vegasdddLoadedJs =
                                    vegasdddLoadedJsRaw
                                        .toString()
                                        .trim();
                                    if (vegasdddLoadedJs
                                        .isNotEmpty) {
                                      _vegasdddPendingLoadedJs =
                                          vegasdddLoadedJs;
                                      VegasdddLoggerService()
                                          .vegasdddLogInfo(
                                        'loadedjs received, will execute ONCE after 6 seconds',
                                      );

                                      Future<void>.delayed(
                                        const Duration(
                                            seconds:
                                            6),
                                            () async {
                                          if (!mounted) {
                                            return;
                                          }
                                          if (_vegasdddLoadedJsExecutedOnce) {
                                            VegasdddLoggerService()
                                                .vegasdddLogInfo(
                                                'Skipping loadedjs: already executed once');
                                            return;
                                          }
                                          if (vegasdddWebViewController ==
                                              null) {
                                            VegasdddLoggerService()
                                                .vegasdddLogWarn(
                                                'Skipping loadedjs execution: controller is null');
                                            return;
                                          }
                                          final String?
                                          vegasdddJsToRun =
                                              _vegasdddPendingLoadedJs;
                                          if (vegasdddJsToRun ==
                                              null ||
                                              vegasdddJsToRun
                                                  .isEmpty) {
                                            return;
                                          }
                                          VegasdddLoggerService()
                                              .vegasdddLogInfo(
                                              'Executing loadedjs from server payload (ONCE, delayed 6s)');
                                          try {
                                            await vegasdddWebViewController
                                                ?.evaluateJavascript(
                                              source:
                                              vegasdddJsToRun,
                                            );
                                            _vegasdddLoadedJsExecutedOnce =
                                            true;
                                          } catch (vegasdddE,
                                          vegasdddSt) {
                                            VegasdddLoggerService()
                                                .vegasdddLogError(
                                                'Error executing delayed loadedjs: $vegasdddE\n$vegasdddSt');
                                          }
                                        },
                                      );
                                    }
                                  }
                                }
                              } else {
                                VegasdddLoggerService()
                                    .vegasdddLogInfo(
                                    'loadedjs ignored: already executed once earlier');
                              }
                            } catch (vegasdddE, vegasdddSt) {
                              VegasdddLoggerService()
                                  .vegasdddLogError(
                                  'Error scheduling loadedjs: $vegasdddE\n$vegasdddSt');
                            }
                          }
                        } catch (vegasdddE, vegasdddSt) {
                          print(
                              'onServerResponse error: $vegasdddE\n$vegasdddSt');
                        }

                        return null;
                      },
                    );

                    vegasdddController
                        .addJavaScriptHandler(
                      handlerName: 'NcupCheckoutAction',
                      callback:
                          (List<dynamic> vegasdddArgs) async {
                        try {
                          print(
                              'WERLOG: MAIN NcupCheckoutAction args=$vegasdddArgs');
                          if (vegasdddArgs.isNotEmpty) {
                            await _vegasdddHandleCheckoutAction(
                                vegasdddArgs.first);
                          }
                        } catch (vegasdddE) {
                          print(
                              'WERLOG: MAIN NcupCheckoutAction error: $vegasdddE');
                        }
                        return null;
                      },
                    );

                    vegasdddController
                        .addJavaScriptHandler(
                      handlerName: 'NcupJSLogger',
                      callback:
                          (List<dynamic> vegasdddArgs) {
                        try {
                          final dynamic vegasdddPayload =
                          vegasdddArgs.isNotEmpty
                              ? vegasdddArgs.first
                              : null;
                          print(
                              'WERLOG: MAIN JS error payload: $vegasdddPayload');
                        } catch (vegasdddE) {
                          print(
                              'WERLOG: NcupJSLogger handler error: $vegasdddE');
                        }
                        return null;
                      },
                    );

                    vegasdddController
                        .addJavaScriptHandler(
                      handlerName: 'NcupPostMessage',
                      callback:
                          (List<dynamic> vegasdddArgs) async {
                        try {
                          if (vegasdddArgs.isEmpty) {
                            return null;
                          }
                          final dynamic vegasdddFirst =
                              vegasdddArgs.first;
                          final dynamic vegasdddDataToHandle =
                          (vegasdddFirst is Map &&
                              vegasdddFirst['data'] !=
                                  null)
                              ? vegasdddFirst['data']
                              : vegasdddFirst;
                          await _vegasdddHandleCheckoutAction(
                              vegasdddDataToHandle);
                        } catch (vegasdddE) {
                          print(
                              'WERLOG: MAIN NcupPostMessage handler error: $vegasdddE');
                        }
                        return null;
                      },
                    );
                  },
                  onPermissionRequest:
                      (vegasdddController, vegasdddRequest) async {
                    return PermissionResponse(
                      resources: vegasdddRequest.resources,
                      action: PermissionResponseAction.GRANT,
                    );
                  },
                  onLoadStart: (
                      InAppWebViewController vegasdddController,
                      Uri? vegasdddUri,
                      ) async {
                    setState(() {
                      vegasdddStartLoadTimestamp =
                          DateTime.now()
                              .millisecondsSinceEpoch;
                    });

                    final Uri? vegasdddViewUri =
                        vegasdddUri;
                    if (vegasdddViewUri != null) {
                      _vegasdddCurrentUrl =
                          vegasdddViewUri.toString();

                      await _vegasdddSwitchUserAgentForUrl(
                          vegasdddViewUri);

                      await _vegasdddUpdateBackButtonVisibility();

                      if (vegasdddIsBareEmail(
                          vegasdddViewUri)) {
                        try {
                          await vegasdddController
                              .stopLoading();
                        } catch (_) {}
                        final Uri vegasdddMailto =
                        vegasdddToMailto(
                            vegasdddViewUri);
                        await vegasdddOpenMailExternal(
                            vegasdddMailto);
                        return;
                      }

                      final String vegasdddScheme =
                      vegasdddViewUri.scheme
                          .toLowerCase();

                      if (vegasdddScheme == 'mailto') {
                        try {
                          await vegasdddController
                              .stopLoading();
                        } catch (_) {}
                        await vegasdddOpenMailExternal(
                            vegasdddViewUri);
                        return;
                      }

                      if (vegasdddIsBankScheme(
                          vegasdddViewUri)) {
                        try {
                          await vegasdddController
                              .stopLoading();
                        } catch (_) {}
                        await vegasdddOpenBank(
                            vegasdddViewUri);
                        return;
                      }

                      if (vegasdddScheme != 'http' &&
                          vegasdddScheme != 'https') {
                        try {
                          await vegasdddController
                              .stopLoading();
                        } catch (_) {}
                        await vegasdddTryOpenUnknownSchemeExternally(
                            vegasdddViewUri);
                      }
                    }
                  },
                  onLoadError: (
                      InAppWebViewController vegasdddController,
                      Uri? vegasdddUri,
                      int vegasdddCode,
                      String vegasdddMessage,
                      ) async {
                    if (vegasdddIsCancelledLoadError(
                        vegasdddDescription:
                        vegasdddMessage)) {
                      print(
                          'WERLOG: ignoring cancelled load (code=$vegasdddCode, url=$vegasdddUri)');
                      return;
                    }

                    final int vegasdddNow =
                        DateTime.now()
                            .millisecondsSinceEpoch;
                    final String vegasdddEvent =
                        'InAppWebViewError(code=$vegasdddCode, message=$vegasdddMessage)';

                    await vegasdddPostStat(
                      vegasdddEvent: vegasdddEvent,
                      vegasdddTimeStart: vegasdddNow,
                      vegasdddTimeFinish: vegasdddNow,
                      vegasdddUrl: vegasdddUri
                          ?.toString() ??
                          '',
                      vegasdddAppSid:
                      vegasdddAnalyticsSpyInstance
                          .vegasdddAppsFlyerUid,
                      vegasdddFirstPageLoadTs:
                      vegasdddFirstPageTimestamp,
                    );
                  },
                  onReceivedError: (
                      InAppWebViewController vegasdddController,
                      WebResourceRequest vegasdddRequest,
                      WebResourceError vegasdddError,
                      ) async {
                    final String vegasdddDescription =
                    (vegasdddError.description ??
                        '')
                        .toString();

                    if (vegasdddIsCancelledLoadError(
                      vegasdddDescription:
                      vegasdddDescription,
                      vegasdddType: vegasdddError.type,
                    )) {
                      print(
                          'WERLOG: ignoring cancelled load (type=${vegasdddError.type}, url=${vegasdddRequest.url})');
                      return;
                    }

                    final int vegasdddNow =
                        DateTime.now()
                            .millisecondsSinceEpoch;
                    final String vegasdddEvent =
                        'WebResourceError(code=$vegasdddError, message=$vegasdddDescription)';

                    await vegasdddPostStat(
                      vegasdddEvent: vegasdddEvent,
                      vegasdddTimeStart: vegasdddNow,
                      vegasdddTimeFinish: vegasdddNow,
                      vegasdddUrl: vegasdddRequest.url
                          ?.toString() ??
                          '',
                      vegasdddAppSid:
                      vegasdddAnalyticsSpyInstance
                          .vegasdddAppsFlyerUid,
                      vegasdddFirstPageLoadTs:
                      vegasdddFirstPageTimestamp,
                    );
                  },
                  onLoadStop: (
                      InAppWebViewController vegasdddController,
                      Uri? vegasdddUri,
                      ) async {
                    setState(() {
                      vegasdddCurrentUrl =
                          vegasdddUri.toString();
                      _vegasdddCurrentUrl =
                          vegasdddCurrentUrl;
                    });

                    if (vegasdddUri != null) {
                      await _vegasdddSwitchUserAgentForUrl(
                          vegasdddUri);
                    }

                    if (!_vegasdddIsAboutBlankUri(
                        vegasdddUri)) {
                      _vegasdddScheduleSafeInstall(
                        vegasdddController,
                        vegasdddLabel: 'parent',
                      );
                    }

                    await vegasdddDebugPrintCurrentUserAgent();

                    await _vegasdddSendAllDataToPageTwice();
                    await _vegasdddUpdateBackButtonVisibility();

                    Future<void>.delayed(
                        const Duration(seconds: 20), () {
                      vegasdddSendLoadedOnce(
                        vegasdddUrl:
                        vegasdddCurrentUrl.toString(),
                        vegasdddTimestart:
                        vegasdddStartLoadTimestamp,
                      );
                    });
                  },
                  onUpdateVisitedHistory:
                      (vegasdddController, vegasdddUrl, vegasdddIsReload) async {
                    if (vegasdddUrl != null &&
                        !_vegasdddIsAboutBlankUri(
                            vegasdddUrl)) {
                      _vegasdddCurrentUrl =
                          vegasdddUrl.toString();
                      await _vegasdddUpdateBackButtonVisibility();
                      await _vegasdddSwitchUserAgentForUrl(
                          vegasdddUrl);
                    }
                  },
                  shouldOverrideUrlLoading:
                      (InAppWebViewController vegasdddController,
                      NavigationAction vegasdddAction) async {
                    final Uri? vegasdddUri =
                        vegasdddAction.request.url;
                    if (vegasdddUri == null) {
                      return NavigationActionPolicy.ALLOW;
                    }

                    _vegasdddCurrentUrl =
                        vegasdddUri.toString();
                    await _vegasdddUpdateBackButtonVisibility();

                    if (_vegasdddIsAboutBlankUri(
                        vegasdddUri)) {
                      return NavigationActionPolicy.ALLOW;
                    }

                    if (vegasdddIsOneLinkUrl(vegasdddUri)) {
                      VegasdddLoggerService().vegasdddLogInfo(
                          'OneLink shouldOverride: ALLOW in WebView: $vegasdddUri');
                      return NavigationActionPolicy.ALLOW;
                    }

                    if (_vegasdddIsGoogleUrl(vegasdddUri)) {
                      _vegasdddIsCurrentlyOnGoogle = true;
                      await _vegasdddApplyGoogleUserAgent();
                      return NavigationActionPolicy.ALLOW;
                    } else {
                      if (_vegasdddIsCurrentlyOnGoogle) {
                        _vegasdddIsCurrentlyOnGoogle =
                        false;
                      }
                      await _vegasdddApplyNormalUserAgentIfNeeded();
                    }

                    if (vegasdddIsBareEmail(vegasdddUri)) {
                      final Uri vegasdddMailto =
                      vegasdddToMailto(vegasdddUri);
                      await vegasdddOpenMailExternal(
                          vegasdddMailto);
                      return NavigationActionPolicy.CANCEL;
                    }

                    final String vegasdddScheme =
                    vegasdddUri.scheme.toLowerCase();

                    if (vegasdddScheme == 'mailto') {
                      await vegasdddOpenMailExternal(
                          vegasdddUri);
                      return NavigationActionPolicy.CANCEL;
                    }

                    if (vegasdddIsBankScheme(
                        vegasdddUri)) {
                      await vegasdddOpenBank(
                          vegasdddUri);
                      return NavigationActionPolicy.CANCEL;
                    }

                    if ((vegasdddScheme == 'http' ||
                        vegasdddScheme == 'https') &&
                        vegasdddIsBankDomain(
                            vegasdddUri)) {
                      await vegasdddOpenBank(
                          vegasdddUri);

                      if (_vegasdddIsAdobeRedirect(
                          vegasdddUri)) {
                        if (context.mounted) {
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) =>
                                  VegasdddAdobeRedirectScreen(
                                      vegasdddUri:
                                      vegasdddUri),
                            ),
                          );
                        }
                        return NavigationActionPolicy.CANCEL;
                      }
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
                    final bool vegasdddIsSocial =
                        vegasdddHost.endsWith(
                            'facebook.com') ||
                            vegasdddHost.endsWith(
                                'instagram.com') ||
                            vegasdddHost.endsWith(
                                'twitter.com') ||
                            vegasdddHost.endsWith(
                                'x.com');

                    if (vegasdddIsSocial) {
                      await vegasdddOpenExternal(
                          vegasdddUri);
                      return NavigationActionPolicy.CANCEL;
                    }

                    if (vegasdddIsPlatformLink(
                        vegasdddUri)) {
                      final Uri vegasdddWebUri =
                      vegasdddHttpizePlatformUri(
                          vegasdddUri);
                      await vegasdddOpenExternal(
                          vegasdddWebUri);
                      return NavigationActionPolicy.CANCEL;
                    }

                    if (vegasdddScheme != 'http' &&
                        vegasdddScheme != 'https') {
                      await vegasdddTryOpenUnknownSchemeExternally(
                          vegasdddUri);
                      return NavigationActionPolicy.CANCEL;
                    }

                    return NavigationActionPolicy.ALLOW;
                  },
                  onCreateWindow:
                  _vegasdddOnCreateWindowHandler,
                  onCloseWindow: (vegasdddController) {
                    print('WERLOG: MAIN onCloseWindow');
                  },
                  onDownloadStartRequest: (
                      InAppWebViewController vegasdddController,
                      DownloadStartRequest vegasdddReq,
                      ) async {
                    await vegasdddOpenExternal(
                        vegasdddReq.url);
                  },
                  onConsoleMessage:
                      (vegasdddController, vegasdddConsoleMessage) {
                    print(
                      'WERLOG: MAIN console: '
                          '${vegasdddConsoleMessage.messageLevel} ${vegasdddConsoleMessage.message}',
                    );
                  },
                ),
                Visibility(
                  visible: !vegasdddVeilVisible,
                  child: const Center(
                    child: Center(child: LoaderScreen(
                      backgroundAsset: 'assets/bgbg.png',
                      logoAsset: 'assets/logo.png',
                    )),
                  ),
                ),
                if (_vegasdddIsPopupVisible &&
                    (_vegasdddPopupUrl != null ||
                        _vegasdddPopupCreateAction !=
                            null))
                  _vegasdddBuildPopupWebView(),
              ],
            ),
          ),
      ],
    );

    final bool vegasdddPopupInWhitelist =
    _vegasdddIsCurrentPopupInWhitelist();

    final bool vegasdddWhitelistMatch =
        (!_vegasdddIsPopupVisible &&
            _vegasdddShowBackButton) ||
            vegasdddPopupInWhitelist;

    final bool vegasdddShouldShowTopBackBar =
        vegasdddWhitelistMatch &&
            !_vegasdddBackButtonHiddenAfterTap;

    final Color vegasdddTopBarColor = _vegasdddSafeAreaEnabled
        ? _vegasdddSafeAreaBackgroundColor
        : Colors.black;

    final Widget vegasdddTopBackBar =
    vegasdddShouldShowTopBackBar
        ? Container(
      color: vegasdddTopBarColor,
      padding:
      const EdgeInsets.only(left: 4, right: 4),
      height: 48,
      child: Row(
        children: [
          IconButton(
            icon: const Icon(
              Icons.arrow_back,
              color: Colors.white,
            ),
            onPressed:
            _vegasdddHandleBackButtonPressed,
          ),
        ],
      ),
    )
        : const SizedBox.shrink();

    final Widget vegasdddFullScreen = Column(
      children: [
        vegasdddTopBackBar,
        Expanded(child: vegasdddWebView),
      ],
    );

    final Widget vegasdddBody = _vegasdddSafeAreaEnabled
        ? SafeArea(
      child: vegasdddFullScreen,
    )
        : vegasdddFullScreen;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: vegasdddBgColor,
        body: SizedBox.expand(
          child: ColoredBox(
            color: vegasdddBgColor,
            child: vegasdddBody,
          ),
        ),
      ),
    );
  }

  bool _vegasdddIsAdobeRedirect(Uri vegasdddUri) {
    final String vegasdddHost =
    vegasdddUri.host.toLowerCase();
    return vegasdddHost == 'c00.adobe.com';
  }
}

// ---------------------- Экран для c00.adobe.com ----------------------

class VegasdddAdobeRedirectScreen extends StatelessWidget {
  final Uri vegasdddUri;

  const VegasdddAdobeRedirectScreen({
    super.key,
    required this.vegasdddUri,
  });

  @override
  Widget build(BuildContext vegasdddContext) {
    return const Scaffold(
      backgroundColor: Color(0xFF111111),
      body: Padding(
        padding: EdgeInsets.all(20),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                "Go to the App Store and download the app.",
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 20,
                ),
              ),
              SizedBox(height: 24),
              SizedBox(height: 40),
            ],
          ),
        ),
      ),
    );
  }
}

// ============================================================================
// main()
// ============================================================================

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await Firebase.initializeApp();
  FirebaseMessaging.onBackgroundMessage(
      vegasdddFcmBackgroundHandler);

  if (Platform.isAndroid) {
    await InAppWebViewController
        .setWebContentsDebuggingEnabled(true);
  }

  tz_data.initializeTimeZones();

  runApp(
    const MaterialApp(
      debugShowCheckedModeBanner: false,
      home: VegasdddHall(),
    ),
  );
}