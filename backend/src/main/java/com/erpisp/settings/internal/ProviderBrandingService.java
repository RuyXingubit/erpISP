package com.erpisp.settings.internal;

import com.erpisp.settings.ProviderBrandingApi;
import com.erpisp.shared.AuditService;
import com.erpisp.shared.BusinessException;
import com.erpisp.shared.ResourceNotFoundException;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.nio.charset.StandardCharsets;
import java.util.Base64;
import java.util.Map;

@Service
public class ProviderBrandingService implements ProviderBrandingApi {

    private static final int MAX_LOGO_BYTES = 1_048_576; // 1 MB

    private final ProviderSettingsRepository repository;
    private final AuditService auditService;

    public ProviderBrandingService(ProviderSettingsRepository repository, AuditService auditService) {
        this.repository = repository;
        this.auditService = auditService;
    }

    public record LogoBinary(byte[] bytes, String contentType) {}

    private record ValidatedLogo(byte[] bytes, String contentType) {}

    @Override
    @Transactional(readOnly = true)
    public BrandingView getPublicBranding() {
        return toView(getOrDefault());
    }

    @Transactional(readOnly = true)
    public LogoBinary getLogoBinary(boolean darkTheme) {
        ProviderSettings s = getOrDefault();
        byte[] bytes = darkTheme ? s.getDarkLogoBytes() : s.getLightLogoBytes();
        String ct = darkTheme ? s.getDarkLogoContentType() : s.getLightLogoContentType();
        if (bytes == null || bytes.length == 0 || ct == null) {
            throw new ResourceNotFoundException("Logotipo não configurado.");
        }
        return new LogoBinary(bytes, ct);
    }

    @Override
    @Transactional
    public BrandingView initializeFromSetup(String providerName, boolean logoOnlyHeader,
                                            String lightLogoBase64, String darkLogoBase64) {
        ProviderSettings settings = repository.findById(ProviderSettings.SINGLETON_ID)
                .orElseGet(() -> new ProviderSettings(providerName));
        applyUpdates(settings, providerName, logoOnlyHeader, lightLogoBase64, false, darkLogoBase64, false);
        repository.save(settings);
        return toView(settings);
    }

    @Transactional
    public BrandingView updateSettings(String providerName,
                                       boolean logoOnlyHeader,
                                       String lightLogoBase64,
                                       boolean removeLightLogo,
                                       String darkLogoBase64,
                                       boolean removeDarkLogo) {
        ProviderSettings settings = repository.findById(ProviderSettings.SINGLETON_ID)
                .orElseGet(() -> new ProviderSettings(providerName));
        applyUpdates(
                settings,
                providerName,
                logoOnlyHeader,
                lightLogoBase64,
                removeLightLogo,
                darkLogoBase64,
                removeDarkLogo
        );
        repository.save(settings);

        auditService.record(
                "PROVIDER_BRANDING_UPDATE",
                "PROVIDER_SETTINGS",
                "1",
                Map.of(
                        "providerName", settings.getProviderName(),
                        "logoOnlyHeader", settings.isLogoOnlyHeader(),
                        "hasLightLogo", settings.getLightLogoBytes() != null,
                        "hasDarkLogo", settings.getDarkLogoBytes() != null
                )
        );
        return toView(settings);
    }

    private void applyUpdates(ProviderSettings settings,
                              String providerName,
                              boolean logoOnlyHeader,
                              String lightLogoBase64,
                              boolean removeLightLogo,
                              String darkLogoBase64,
                              boolean removeDarkLogo) {
        if (providerName == null || providerName.isBlank()) {
            throw new BusinessException("Informe o nome do provedor.");
        }
        settings.updateMeta(providerName, logoOnlyHeader);

        if (removeLightLogo) {
            settings.clearLightLogo();
        } else if (lightLogoBase64 != null && !lightLogoBase64.isBlank()) {
            ValidatedLogo light = decodeAndValidateImage(lightLogoBase64);
            settings.setLightLogo(light.bytes(), light.contentType());
        }

        if (removeDarkLogo) {
            settings.clearDarkLogo();
        } else if (darkLogoBase64 != null && !darkLogoBase64.isBlank()) {
            ValidatedLogo dark = decodeAndValidateImage(darkLogoBase64);
            settings.setDarkLogo(dark.bytes(), dark.contentType());
        }
    }

    private ProviderSettings getOrDefault() {
        return repository.findById(ProviderSettings.SINGLETON_ID)
                .orElseGet(() -> new ProviderSettings("Provedor"));
    }

    private static BrandingView toView(ProviderSettings s) {
        boolean hasLight = s.getLightLogoBytes() != null && s.getLightLogoBytes().length > 0;
        boolean hasDark = s.getDarkLogoBytes() != null && s.getDarkLogoBytes().length > 0;
        long ver = s.getUpdatedAt().toEpochMilli();
        return new BrandingView(
                s.getProviderName(),
                s.isLogoOnlyHeader(),
                hasLight,
                hasDark,
                hasLight ? "/api/branding/logo/light?v=" + ver : null,
                hasDark ? "/api/branding/logo/dark?v=" + ver : null,
                s.getUpdatedAt()
        );
    }

    private static ValidatedLogo decodeAndValidateImage(String rawBase64) {
        String cleaned = rawBase64.trim();
        int commaIdx = cleaned.indexOf(',');
        if (cleaned.startsWith("data:") && commaIdx > 0) {
            cleaned = cleaned.substring(commaIdx + 1);
        }

        byte[] bytes;
        try {
            bytes = Base64.getDecoder().decode(cleaned);
        } catch (IllegalArgumentException e) {
            throw new BusinessException("Arquivo de logotipo inválido (codificação Base64 malformada).");
        }

        if (bytes.length == 0) {
            throw new BusinessException("O arquivo de logotipo está vazio.");
        }
        if (bytes.length > MAX_LOGO_BYTES) {
            throw new BusinessException("O logotipo deve ter no máximo 1 MB.");
        }

        String mime = detectSafeImageMime(bytes);
        if (mime == null) {
            throw new BusinessException("Formato de logotipo não suportado. Use PNG, JPG ou WebP.");
        }
        return new ValidatedLogo(bytes, mime);
    }

    private static String detectSafeImageMime(byte[] b) {
        // PNG: 89 50 4E 47 0D 0A 1A 0A
        if (b.length >= 8
                && (b[0] & 0xFF) == 0x89
                && b[1] == 0x50
                && b[2] == 0x4E
                && b[3] == 0x47
                && b[4] == 0x0D
                && b[5] == 0x0A
                && b[6] == 0x1A
                && b[7] == 0x0A) {
            return "image/png";
        }
        // JPEG: FF D8 FF
        if (b.length >= 3
                && (b[0] & 0xFF) == 0xFF
                && (b[1] & 0xFF) == 0xD8
                && (b[2] & 0xFF) == 0xFF) {
            return "image/jpeg";
        }
        // WebP: "RIFF" .... "WEBP"
        if (b.length >= 12) {
            String riff = new String(b, 0, 4, StandardCharsets.US_ASCII);
            String webp = new String(b, 8, 4, StandardCharsets.US_ASCII);
            if ("RIFF".equals(riff) && "WEBP".equals(webp)) {
                return "image/webp";
            }
        }
        return null;
    }
}
