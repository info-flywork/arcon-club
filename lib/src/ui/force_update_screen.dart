import 'dart:io' show Platform;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../api/api_client.dart';
import '../config.dart';
import '../i18n/i18n.dart';

class AppVersionPolicy {
  const AppVersionPolicy({
    required this.minVersion,
    required this.minBuild,
    required this.force,
    required this.iosStoreUrl,
    required this.androidStoreUrl,
    required this.message,
  });

  final String minVersion;
  final int minBuild;
  final bool force;
  final String iosStoreUrl;
  final String androidStoreUrl;
  final String message;

  factory AppVersionPolicy.fromJson(Map<String, dynamic> j) => AppVersionPolicy(
        minVersion: '${j['min_version'] ?? '0.0.0'}',
        minBuild: int.tryParse('${j['min_build'] ?? 0}') ?? 0,
        force: j['force'] != false && j['force'] != 0 && '${j['force']}' != '0',
        iosStoreUrl: '${j['ios_store_url'] ?? ''}',
        androidStoreUrl: '${j['android_store_url'] ?? ''}',
        message: '${j['message'] ?? ''}',
      );

  String get storeUrl {
    if (Platform.isIOS) return iosStoreUrl;
    return androidStoreUrl;
  }
}

Future<AppVersionPolicy?> fetchForceUpdateIfNeeded(ArconApi api) async {
  try {
    final policy = AppVersionPolicy.fromJson(await api.appVersionPolicy());
    if (!policy.force) return null;
    final info = await PackageInfo.fromPlatform();
    final build = int.tryParse(info.buildNumber) ?? 0;
    final version = info.version;
    final buildTooOld = policy.minBuild > 0 && build < policy.minBuild;
    final versionTooOld = policy.minVersion.isNotEmpty &&
        policy.minVersion != '0.0.0' &&
        _compareSemver(version, policy.minVersion) < 0;
    if (buildTooOld || versionTooOld) return policy;
    return null;
  } catch (_) {
    return null;
  }
}

int _compareSemver(String a, String b) {
  List<int> parts(String s) => s
      .split(RegExp(r'[^0-9]+'))
      .where((e) => e.isNotEmpty)
      .map((e) => int.tryParse(e) ?? 0)
      .toList();
  final pa = parts(a);
  final pb = parts(b);
  final n = pa.length > pb.length ? pa.length : pb.length;
  for (var i = 0; i < n; i++) {
    final x = i < pa.length ? pa[i] : 0;
    final y = i < pb.length ? pb[i] : 0;
    if (x != y) return x.compareTo(y);
  }
  return 0;
}

class ForceUpdateScreen extends StatelessWidget {
  const ForceUpdateScreen({super.key, required this.config, required this.policy});

  final ArconAppConfig config;
  final AppVersionPolicy policy;

  Future<void> _openStore() async {
    final url = policy.storeUrl.trim();
    if (url.isEmpty) return;
    final uri = Uri.tryParse(url);
    if (uri == null) return;
    if (Platform.isAndroid && policy.androidStoreUrl.contains('id=')) {
      final id = RegExp(r'id=([a-zA-Z0-9._]+)').firstMatch(policy.androidStoreUrl)?.group(1);
      if (id != null) {
        try {
          if (await launchUrl(Uri.parse('market://details?id=$id'), mode: LaunchMode.externalApplication)) {
            return;
          }
        } catch (_) {}
      }
    }
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  @override
  Widget build(BuildContext context) {
    final msg = policy.message.trim().isEmpty
        ? tx('Devam etmek için uygulamayı güncellemeniz gerekiyor.')
        : policy.message;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final bg = dark ? const Color(0xFF050608) : Colors.white;
    final ink = dark ? Colors.white : const Color(0xFF111111);
    final muted = dark ? const Color(0xFF8E8E93) : const Color(0xFF8A8A8E);

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
      child: Scaffold(
        backgroundColor: bg,
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(28, 24, 28, 28),
            child: Column(
              children: [
                const Spacer(flex: 2),
                Container(
                  width: 72,
                  height: 72,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: dark ? const Color(0xFF1C1C1E) : const Color(0xFFF2F2F7),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(CupertinoIcons.arrow_down_circle, size: 36, color: ink),
                ),
                const SizedBox(height: 28),
                Text(
                  tx('Güncelleme gerekli'),
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 26, fontWeight: FontWeight.w700, color: ink, letterSpacing: -0.4),
                ),
                const SizedBox(height: 12),
                Text(
                  msg,
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w400, color: muted, height: 1.4),
                ),
                const SizedBox(height: 10),
                Text(
                  config.title,
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: muted),
                ),
                const Spacer(flex: 3),
                SizedBox(
                  width: double.infinity,
                  height: 52,
                  child: FilledButton(
                    onPressed: _openStore,
                    style: FilledButton.styleFrom(
                      backgroundColor: ink,
                      foregroundColor: bg,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
                      textStyle: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
                    ),
                    child: Text(tx('Güncelle')),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
