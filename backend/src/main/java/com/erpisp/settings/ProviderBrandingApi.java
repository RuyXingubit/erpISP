package com.erpisp.settings;

import java.time.Instant;

public interface ProviderBrandingApi {

    record BrandingView(
            String providerName,
            boolean logoOnlyHeader,
            boolean hasLightLogo,
            boolean hasDarkLogo,
            String lightLogoUrl,
            String darkLogoUrl,
            Instant updatedAt
    ) {}

    BrandingView getPublicBranding();

    BrandingView initializeFromSetup(
            String providerName,
            boolean logoOnlyHeader,
            String lightLogoBase64,
            String darkLogoBase64
    );
}
