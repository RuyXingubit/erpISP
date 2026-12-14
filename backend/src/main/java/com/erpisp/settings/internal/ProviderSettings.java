package com.erpisp.settings.internal;

import jakarta.persistence.Column;
import jakarta.persistence.Entity;
import jakarta.persistence.Id;
import jakarta.persistence.Table;

import java.time.Instant;

@Entity
@Table(name = "provider_settings", schema = "erp")
public class ProviderSettings {

    public static final short SINGLETON_ID = 1;

    @Id
    private Short id = SINGLETON_ID;

    @Column(name = "provider_name", nullable = false, length = 120)
    private String providerName;

    @Column(name = "logo_only_header", nullable = false)
    private boolean logoOnlyHeader;

    @Column(name = "light_logo_bytes")
    private byte[] lightLogoBytes;

    @Column(name = "light_logo_content_type", length = 40)
    private String lightLogoContentType;

    @Column(name = "dark_logo_bytes")
    private byte[] darkLogoBytes;

    @Column(name = "dark_logo_content_type", length = 40)
    private String darkLogoContentType;

    @Column(name = "updated_at", nullable = false)
    private Instant updatedAt = Instant.now();

    protected ProviderSettings() {}

    public ProviderSettings(String providerName) {
        this.id = SINGLETON_ID;
        this.providerName = providerName.trim();
        this.logoOnlyHeader = false;
        this.updatedAt = Instant.now();
    }

    public Short getId() { return id; }
    public String getProviderName() { return providerName; }
    public boolean isLogoOnlyHeader() { return logoOnlyHeader; }
    public byte[] getLightLogoBytes() { return lightLogoBytes; }
    public String getLightLogoContentType() { return lightLogoContentType; }
    public byte[] getDarkLogoBytes() { return darkLogoBytes; }
    public String getDarkLogoContentType() { return darkLogoContentType; }
    public Instant getUpdatedAt() { return updatedAt; }

    public void updateMeta(String providerName, boolean logoOnlyHeader) {
        this.providerName = providerName.trim();
        this.logoOnlyHeader = logoOnlyHeader;
        this.updatedAt = Instant.now();
    }

    public void setLightLogo(byte[] bytes, String contentType) {
        this.lightLogoBytes = bytes;
        this.lightLogoContentType = contentType;
        this.updatedAt = Instant.now();
    }

    public void clearLightLogo() {
        this.lightLogoBytes = null;
        this.lightLogoContentType = null;
        this.updatedAt = Instant.now();
    }

    public void setDarkLogo(byte[] bytes, String contentType) {
        this.darkLogoBytes = bytes;
        this.darkLogoContentType = contentType;
        this.updatedAt = Instant.now();
    }

    public void clearDarkLogo() {
        this.darkLogoBytes = null;
        this.darkLogoContentType = null;
        this.updatedAt = Instant.now();
    }
}
