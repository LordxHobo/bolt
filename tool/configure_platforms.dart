// Applies the few native settings Relay needs on top of the android/ and ios/
// folders that `flutter create` generates. Safe to run more than once.
//
//   flutter create --platforms=android,ios --org io.github.relayapp --project-name relay .
//   dart run tool/configure_platforms.dart
import 'dart:io';

const appName = 'Bolt';

void main() {
  _android();
  _ios();
  stdout.writeln('Platform configuration done.');
}

void _android() {
  final manifest = File('android/app/src/main/AndroidManifest.xml');
  if (!manifest.existsSync()) {
    stderr.writeln('android/ not found - run flutter create first.');
    return;
  }
  var s = manifest.readAsStringSync();
  if (!s.contains('android.permission.INTERNET')) {
    s = s.replaceFirst(
      '<application',
      '<uses-permission android:name="android.permission.INTERNET"/>\n    <application',
    );
  }
  s = s.replaceFirst(RegExp(r'android:label="[^"]*"'), 'android:label="$appName"');
  // The player streams from Relay's own relay at http://127.0.0.1, which
  // Android blocks by default (no HTTPS on the phone's loopback).
  if (!s.contains('usesCleartextTraffic')) {
    s = s.replaceFirst('<application', '<application\n        android:usesCleartextTraffic="true"');
  }
  // Use the older Skia renderer on Android. Impeller (the default) shows a
  // blank screen on some emulators such as BlueStacks. Ignored if unsupported.
  if (!s.contains('EnableImpeller')) {
    s = s.replaceFirstMapped(
      RegExp(r'<application[^>]*>'),
      (m) => '${m.group(0)}\n        <meta-data android:name="io.flutter.embedding.android.EnableImpeller" android:value="false" />',
    );
  }
  // relay:// links (taps on live alerts) open Relay; app_links handles them,
  // so Flutter's own deep-link handling is turned off.
  if (!s.contains('android:scheme="relay"')) {
    s = s.replaceFirstMapped(
      RegExp(r'(<activity[^>]*android:name="\.MainActivity"[^>]*>)'),
      (m) => '${m.group(1)}\n'
          '            <meta-data android:name="flutter_deeplinking_enabled" android:value="false" />\n'
          '            <intent-filter>\n'
          '                <action android:name="android.intent.action.VIEW" />\n'
          '                <category android:name="android.intent.category.DEFAULT" />\n'
          '                <category android:name="android.intent.category.BROWSABLE" />\n'
          '                <data android:scheme="relay" />\n'
          '            </intent-filter>',
    );
  }
  // Fire TV / Android TV: installable without a touchscreen, listed on the
  // TV's home screen, with a banner picture there.
  if (!s.contains('android.hardware.touchscreen')) {
    s = s.replaceFirst(
      '<application',
      '<uses-feature android:name="android.hardware.touchscreen" android:required="false" />\n'
          '    <uses-feature android:name="android.software.leanback" android:required="false" />\n'
          '    <application',
    );
  }
  if (!s.contains('LEANBACK_LAUNCHER')) {
    s = s.replaceFirstMapped(
      RegExp(r'<category android:name="android\.intent\.category\.LAUNCHER"\s*/>'),
      (m) => '${m.group(0)}\n'
          '                <category android:name="android.intent.category.LEANBACK_LAUNCHER"/>',
    );
  }
  final banner = File('assets/tv/banner.png');
  if (banner.existsSync()) {
    final dir = Directory('android/app/src/main/res/drawable-xhdpi')..createSync(recursive: true);
    banner.copySync('${dir.path}/tv_banner.png');
    if (!s.contains('android:banner')) {
      s = s.replaceFirst('<application', '<application\n        android:banner="@drawable/tv_banner"');
    }
  }
  manifest.writeAsStringSync(s);
  stdout.writeln('Patched ${manifest.path}');

  // flutter_inappwebview needs minSdk 19+, video_player 21+; Flutter's default
  // is already higher, but older templates hard-code a lower number.
  for (final name in ['android/app/build.gradle.kts', 'android/app/build.gradle']) {
    final gradle = File(name);
    if (!gradle.existsSync()) continue;
    var g = gradle.readAsStringSync();
    g = g.replaceAllMapped(RegExp(r'minSdk(Version)?\s*=?\s*(\d+)'), (m) {
      final v = int.parse(m.group(2)!);
      return v < 24 ? m.group(0)!.replaceFirst(m.group(2)!, '24') : m.group(0)!;
    });
    // Make sure the release build reads proguard-rules.pro (written below).
    // Flutter usually adds it already; listing it twice is harmless.
    if (!g.contains('proguard-rules.pro')) {
      final kts = name.endsWith('.kts');
      g = g.replaceFirstMapped(
        RegExp(r'signingConfig\s*=?\s*signingConfigs\.getByName\("debug"\)'),
        (m) => kts
            ? '${m.group(0)}\n            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro")'
            : "${m.group(0)}\n            proguardFiles getDefaultProguardFile('proguard-android-optimize.txt'), 'proguard-rules.pro'",
      );
    }
    gradle.writeAsStringSync(g);
  }

  // R8 (the release-build optimizer) has broken plugin code at runtime, e.g.
  // "NoSuchMethodError ... SharedPreferencesApiRegistrar.getAll". Keep plugin
  // classes as they are and skip the optimization pass; the size cost is small.
  final rules = File('android/app/proguard-rules.pro');
  const relayRules = '''
# --- Relay ---
-dontoptimize
-keep class io.flutter.plugins.** { *; }
-keep class dev.flutter.pigeon.** { *; }
-keep class com.pichillilorenzo.** { *; }
-keep class com.it_nomads.fluttersecurestorage.** { *; }
-keep class dev.fluttercommunity.plus.** { *; }
-keep class com.llfbandit.app_links.** { *; }
''';
  final existing = rules.existsSync() ? rules.readAsStringSync() : '';
  if (!existing.contains('# --- Relay ---')) {
    rules.writeAsStringSync('$existing\n$relayRules');
    stdout.writeln('Wrote ${rules.path}');
  }
}

void _ios() {
  final plist = File('ios/Runner/Info.plist');
  if (!plist.existsSync()) {
    stderr.writeln('ios/ not found - run flutter create first.');
    return;
  }
  var s = plist.readAsStringSync();
  s = s.replaceFirstMapped(
    RegExp(r'(<key>CFBundleDisplayName</key>\s*<string>)[^<]*(</string>)'),
    (m) => '${m.group(1)}$appName${m.group(2)}',
  );
  // Allow the video player to load from Relay's local relay (http://127.0.0.1).
  if (!s.contains('NSAppTransportSecurity')) {
    s = s.replaceFirst(
      RegExp(r'</dict>\s*</plist>\s*$'),
      '\t<key>NSAppTransportSecurity</key>\n'
      '\t<dict>\n'
      '\t\t<key>NSAllowsLocalNetworking</key>\n'
      '\t\t<true/>\n'
      '\t\t<key>NSAllowsArbitraryLoadsForMedia</key>\n'
      '\t\t<true/>\n'
      '\t</dict>\n'
      '</dict>\n</plist>\n',
    );
  }
  // Keep playing (and allow picture-in-picture) when Relay is in the
  // background.
  // TestFlight: Bolt only uses standard encryption (HTTPS), so App Store
  // Connect doesn't need to ask about export rules for every build.
  if (!s.contains('ITSAppUsesNonExemptEncryption')) {
    s = s.replaceFirst(
      RegExp(r'</dict>\s*</plist>\s*$'),
      '\t<key>ITSAppUsesNonExemptEncryption</key>\n\t<false/>\n</dict>\n</plist>\n',
    );
  }
  if (!s.contains('UIBackgroundModes')) {
    s = s.replaceFirst(
      RegExp(r'</dict>\s*</plist>\s*$'),
      '\t<key>UIBackgroundModes</key>\n'
      '\t<array>\n'
      '\t\t<string>audio</string>\n'
      '\t</array>\n'
      '</dict>\n</plist>\n',
    );
  }
  // relay:// links (taps on live alerts) open Relay; app_links handles them.
  if (!s.contains('<string>relay</string>')) {
    s = s.replaceFirst(
      RegExp(r'</dict>\s*</plist>\s*$'),
      '\t<key>CFBundleURLTypes</key>\n'
      '\t<array>\n'
      '\t\t<dict>\n'
      '\t\t\t<key>CFBundleURLName</key>\n'
      '\t\t\t<string>io.github.relayapp.relay</string>\n'
      '\t\t\t<key>CFBundleURLSchemes</key>\n'
      '\t\t\t<array>\n'
      '\t\t\t\t<string>relay</string>\n'
      '\t\t\t</array>\n'
      '\t\t</dict>\n'
      '\t</array>\n'
      '</dict>\n</plist>\n',
    );
  }
  // Sending your sign-ins to Bolt on a TV goes over the home Wi-Fi, which
  // iOS asks permission for.
  if (!s.contains('NSCameraUsageDescription')) {
    s = s.replaceFirst(
      RegExp(r'</dict>\s*</plist>\s*$'),
      '\t<key>NSCameraUsageDescription</key>\n'
      '\t<string>Bolt scans the QR code on your TV to send it your sign-ins.</string>\n'
      '</dict>\n</plist>\n',
    );
  }
  if (!s.contains('NSLocalNetworkUsageDescription')) {
    s = s.replaceFirst(
      RegExp(r'</dict>\s*</plist>\s*$'),
      '\t<key>NSLocalNetworkUsageDescription</key>\n'
      '\t<string>Bolt sends your sign-ins to Bolt on your TV over your home Wi-Fi.</string>\n'
      '</dict>\n</plist>\n',
    );
  }
  if (!s.contains('FlutterDeepLinkingEnabled')) {
    s = s.replaceFirst(
      RegExp(r'</dict>\s*</plist>\s*$'),
      '\t<key>FlutterDeepLinkingEnabled</key>\n'
      '\t<false/>\n'
      '</dict>\n</plist>\n',
    );
  }
  plist.writeAsStringSync(s);
  stdout.writeln('Patched ${plist.path}');

  // The Amazon IVS player needs iOS 14. CocoaPods takes the app's minimum
  // iOS version from the Xcode project when the Podfile doesn't set one.
  final project = File('ios/Runner.xcodeproj/project.pbxproj');
  if (project.existsSync()) {
    final p = project.readAsStringSync().replaceAllMapped(
      RegExp(r'IPHONEOS_DEPLOYMENT_TARGET = (\d+)\.(\d+);'),
      (m) => int.parse(m.group(1)!) < 14 ? 'IPHONEOS_DEPLOYMENT_TARGET = 14.0;' : m.group(0)!,
    );
    project.writeAsStringSync(p);
    stdout.writeln('Patched ${project.path} (iOS 14 minimum)');
  }
}
