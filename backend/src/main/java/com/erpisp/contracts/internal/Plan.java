package com.erpisp.contracts.internal;

import jakarta.persistence.*;

import java.math.BigDecimal;
import java.time.Instant;
import java.util.UUID;

@Entity
@Table(name = "plans", schema = "erp")
public class Plan {

    @Id
    private UUID id;

    @Column(nullable = false, unique = true, length = 64)
    private String code;

    @Column(nullable = false, length = 120)
    private String name;

    @Column(name = "download_kbps", nullable = false)
    private int downloadKbps;

    @Column(name = "upload_kbps", nullable = false)
    private int uploadKbps;

    @Column(name = "monthly_price", nullable = false, precision = 10, scale = 2)
    private BigDecimal monthlyPrice;

    @Column(name = "is_block_profile", nullable = false)
    private boolean blockProfile;

    @Column(nullable = false)
    private boolean active = true;

    @Column(name = "created_at", nullable = false, updatable = false)
    private Instant createdAt = Instant.now();

    protected Plan() {}

    public Plan(UUID id, String code, String name, int downloadKbps, int uploadKbps,
                BigDecimal monthlyPrice, boolean blockProfile) {
        this.id = id;
        this.code = normalizeCode(code);
        this.name = name.trim();
        this.downloadKbps = downloadKbps;
        this.uploadKbps = uploadKbps;
        this.monthlyPrice = monthlyPrice;
        this.blockProfile = blockProfile;
        this.active = true;
        this.createdAt = Instant.now();
    }

    public static String normalizeCode(String raw) {
        return raw.trim().toUpperCase().replaceAll("[^A-Z0-9_\\-]", "_");
    }

    public UUID getId() { return id; }
    public String getCode() { return code; }
    public String getName() { return name; }
    public int getDownloadKbps() { return downloadKbps; }
    public int getUploadKbps() { return uploadKbps; }
    public BigDecimal getMonthlyPrice() { return monthlyPrice; }
    public boolean isBlockProfile() { return blockProfile; }
    public boolean isActive() { return active; }
    public Instant getCreatedAt() { return createdAt; }

    public void update(String name, int downloadKbps, int uploadKbps, BigDecimal monthlyPrice, boolean active) {
        this.name = name.trim();
        this.downloadKbps = downloadKbps;
        this.uploadKbps = uploadKbps;
        this.monthlyPrice = monthlyPrice;
        if (!this.blockProfile) {
            this.active = active;
        }
    }
}
