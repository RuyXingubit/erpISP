package com.erpisp.network.internal;

import jakarta.persistence.*;

import java.time.Instant;
import java.util.UUID;

@Entity
@Table(name = "nas_devices", schema = "erp")
public class NasDevice {

    @Id
    private UUID id;

    @Column(nullable = false, length = 100)
    private String name;

    @Column(name = "ip_address", nullable = false, unique = true, length = 64)
    private String ipAddress;

    @Column(name = "secret_encrypted", nullable = false)
    private String secretEncrypted;

    @Column(name = "coa_port", nullable = false)
    private int coaPort;

    @Column(name = "nas_type", nullable = false, length = 40)
    private String nasType;

    @Column(length = 255)
    private String description;

    @Column(nullable = false)
    private boolean active = true;

    @Column(name = "created_at", nullable = false, updatable = false)
    private Instant createdAt = Instant.now();

    protected NasDevice() {}

    public NasDevice(UUID id, String name, String ipAddress, String secretEncrypted,
                     int coaPort, String nasType, String description) {
        this.id = id;
        this.name = name.trim();
        this.ipAddress = ipAddress.trim();
        this.secretEncrypted = secretEncrypted;
        this.coaPort = coaPort > 0 ? coaPort : 3799;
        this.nasType = (nasType == null || nasType.isBlank()) ? "other" : nasType.trim();
        this.description = description != null ? description.trim() : null;
        this.active = true;
        this.createdAt = Instant.now();
    }

    public UUID getId() { return id; }
    public String getName() { return name; }
    public String getIpAddress() { return ipAddress; }
    public String getSecretEncrypted() { return secretEncrypted; }
    public int getCoaPort() { return coaPort; }
    public String getNasType() { return nasType; }
    public String getDescription() { return description; }
    public boolean isActive() { return active; }
    public Instant getCreatedAt() { return createdAt; }

    public void update(String name, String secretEncrypted, int coaPort,
                       String nasType, String description, boolean active) {
        this.name = name.trim();
        if (secretEncrypted != null) {
            this.secretEncrypted = secretEncrypted;
        }
        this.coaPort = coaPort > 0 ? coaPort : 3799;
        this.nasType = (nasType == null || nasType.isBlank()) ? "other" : nasType.trim();
        this.description = description != null ? description.trim() : null;
        this.active = active;
    }
}
