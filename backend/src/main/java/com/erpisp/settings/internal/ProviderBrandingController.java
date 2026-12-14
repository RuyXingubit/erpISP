package com.erpisp.settings.internal;

import com.erpisp.settings.ProviderBrandingApi;
import jakarta.validation.Valid;
import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.Size;
import org.springframework.http.CacheControl;
import org.springframework.http.HttpHeaders;
import org.springframework.http.MediaType;
import org.springframework.http.ResponseEntity;
import org.springframework.security.access.prepost.PreAuthorize;
import org.springframework.web.bind.annotation.*;

import java.time.Duration;

@RestController
@RequestMapping("/api")
public class ProviderBrandingController {

    private final ProviderBrandingService brandingService;

    public ProviderBrandingController(ProviderBrandingService brandingService) {
        this.brandingService = brandingService;
    }

    public record UpdateProviderBrandingRequest(
            @NotBlank @Size(max = 120) String providerName,
            boolean logoOnlyHeader,
            String lightLogoBase64,
            boolean removeLightLogo,
            String darkLogoBase64,
            boolean removeDarkLogo
    ) {}

    @GetMapping("/branding")
    public ProviderBrandingApi.BrandingView getBranding() {
        return brandingService.getPublicBranding();
    }

    @GetMapping("/branding/logo/light")
    public ResponseEntity<byte[]> getLightLogo() {
        return buildLogoResponse(brandingService.getLogoBinary(false));
    }

    @GetMapping("/branding/logo/dark")
    public ResponseEntity<byte[]> getDarkLogo() {
        return buildLogoResponse(brandingService.getLogoBinary(true));
    }

    @PutMapping("/settings/provider")
    @PreAuthorize("hasRole('ADMIN')")
    public ProviderBrandingApi.BrandingView updateBranding(
            @Valid @RequestBody UpdateProviderBrandingRequest request
    ) {
        return brandingService.updateSettings(
                request.providerName(),
                request.logoOnlyHeader(),
                request.lightLogoBase64(),
                request.removeLightLogo(),
                request.darkLogoBase64(),
                request.removeDarkLogo()
        );
    }

    private static ResponseEntity<byte[]> buildLogoResponse(ProviderBrandingService.LogoBinary logo) {
        return ResponseEntity.ok()
                .contentType(MediaType.parseMediaType(logo.contentType()))
                .cacheControl(CacheControl.maxAge(Duration.ofDays(30)).cachePublic())
                .header(HttpHeaders.CONTENT_DISPOSITION, "inline")
                .header("Content-Security-Policy", "default-src 'none'")
                .body(logo.bytes());
    }
}
