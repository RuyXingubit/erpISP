import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'api_client.dart';
import 'browser_bridge.dart';

class BrandingStore extends ChangeNotifier {
  final ApiClient api;

  String _providerName = 'Provedor';
  bool _logoOnlyHeader = false;
  bool _hasLightLogo = false;
  bool _hasDarkLogo = false;
  String? _lightLogoUrl;
  String? _darkLogoUrl;

  BrandingStore(this.api, {String initialName = 'Provedor'})
      : _providerName = initialName {
    setBrowserTitle(_providerName);
  }

  String get providerName => _providerName;
  bool get logoOnlyHeader => _logoOnlyHeader;
  bool get hasLightLogo => _hasLightLogo;
  bool get hasDarkLogo => _hasDarkLogo;
  String? get lightLogoUrl =>
      _lightLogoUrl != null ? api.resolveUrl(_lightLogoUrl!) : null;
  String? get darkLogoUrl =>
      _darkLogoUrl != null ? api.resolveUrl(_darkLogoUrl!) : null;

  Future<void> load() async {
    try {
      final data = await api.get('/api/branding') as Map<String, dynamic>;
      applyJson(data);
    } catch (_) {
      // Mantém fallback neutro até que a API responda
    }
  }

  Future<void> updateSettings({
    required String providerName,
    required bool logoOnlyHeader,
    String? lightLogoBase64,
    bool removeLightLogo = false,
    String? darkLogoBase64,
    bool removeDarkLogo = false,
  }) async {
    final data = await api.put(
      '/api/settings/provider',
      body: {
        'providerName': providerName.trim(),
        'logoOnlyHeader': logoOnlyHeader,
        'lightLogoBase64': lightLogoBase64,
        'removeLightLogo': removeLightLogo,
        'darkLogoBase64': darkLogoBase64,
        'removeDarkLogo': removeDarkLogo,
      },
    ) as Map<String, dynamic>;
    applyJson(data);
  }

  void applyJson(Map<String, dynamic> data) {
    final name = data['providerName']?.toString().trim();
    _providerName = (name != null && name.isNotEmpty) ? name : 'Provedor';
    _logoOnlyHeader = data['logoOnlyHeader'] == true;
    _hasLightLogo = data['hasLightLogo'] == true;
    _hasDarkLogo = data['hasDarkLogo'] == true;
    _lightLogoUrl = data['lightLogoUrl']?.toString();
    _darkLogoUrl = data['darkLogoUrl']?.toString();
    setBrowserTitle(_providerName);
    notifyListeners();
  }
}

class ProviderBrandWidget extends StatelessWidget {
  final BrandingStore branding;
  final double maxLogoHeight;
  final double maxLogoWidth;
  final double fontSize;
  final bool? forceDarkTheme;
  final String? overrideName;
  final bool? overrideLogoOnly;
  final Uint8List? overrideLightBytes;
  final bool hideSavedLight;
  final Uint8List? overrideDarkBytes;
  final bool hideSavedDark;

  const ProviderBrandWidget({
    super.key,
    required this.branding,
    this.maxLogoHeight = 32,
    this.maxLogoWidth = 170,
    this.fontSize = 19,
    this.forceDarkTheme,
    this.overrideName,
    this.overrideLogoOnly,
    this.overrideLightBytes,
    this.hideSavedLight = false,
    this.overrideDarkBytes,
    this.hideSavedDark = false,
  });

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: branding,
      builder: (context, _) {
        final isDark = forceDarkTheme ?? (Theme.of(context).brightness == Brightness.dark);
        final rawName = (overrideName ?? branding.providerName).trim();
        final displayName = rawName.isEmpty ? 'Provedor' : rawName;
        final logoOnly = overrideLogoOnly ?? branding.logoOnlyHeader;

        final lightWidget = _resolveSingleLogo(
          overrideBytes: overrideLightBytes,
          savedUrl: hideSavedLight ? null : branding.lightLogoUrl,
        );
        final darkWidget = _resolveSingleLogo(
          overrideBytes: overrideDarkBytes,
          savedUrl: hideSavedDark ? null : branding.darkLogoUrl,
        );

        final activeLogo = isDark
            ? (darkWidget ?? lightWidget)
            : (lightWidget ?? darkWidget);

        final textColor = isDark ? Colors.white : const Color(0xFF0F172A);

        if (activeLogo != null && logoOnly) {
          return ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: maxLogoHeight,
              maxWidth: maxLogoWidth,
            ),
            child: activeLogo,
          );
        }

        if (activeLogo != null) {
          return Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: maxLogoHeight,
                  maxWidth: maxLogoHeight * 2.5,
                ),
                child: activeLogo,
              ),
              const SizedBox(width: 10),
              Flexible(
                child: Text(
                  displayName,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: fontSize,
                    fontWeight: FontWeight.bold,
                    color: textColor,
                  ),
                ),
              ),
            ],
          );
        }

        return Text(
          displayName,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: fontSize,
            fontWeight: FontWeight.bold,
            color: textColor,
          ),
        );
      },
    );
  }

  Widget? _resolveSingleLogo({Uint8List? overrideBytes, String? savedUrl}) {
    if (overrideBytes != null && overrideBytes.isNotEmpty) {
      return Image.memory(
        overrideBytes,
        fit: BoxFit.contain,
      );
    }
    if (savedUrl != null && savedUrl.isNotEmpty) {
      return Image.network(
        savedUrl,
        fit: BoxFit.contain,
        errorBuilder: (_, _, _) => const SizedBox.shrink(),
      );
    }
    return null;
  }
}
