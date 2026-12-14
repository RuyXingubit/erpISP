package com.erpisp.customers.internal;

import jakarta.persistence.*;

import java.math.BigDecimal;
import java.time.Instant;
import java.util.UUID;

@Entity
@Table(name = "customer_addresses", schema = "erp")
public class CustomerAddress {

    @Id
    private UUID id;

    @Column(name = "customer_id", nullable = false)
    private UUID customerId;

    @Column(nullable = false, length = 60)
    private String label;

    @Column(nullable = false, length = 180)
    private String street;

    @Column(nullable = false, length = 30)
    private String number;

    @Column(nullable = false, length = 120)
    private String neighborhood;

    @Column(nullable = false, length = 120)
    private String city;

    @Column(nullable = false, length = 2)
    private String state;

    @Column(name = "zip_code", length = 16)
    private String zipCode;

    @Column(length = 255)
    private String reference;

    @Column(precision = 10, scale = 7)
    private BigDecimal latitude;

    @Column(precision = 10, scale = 7)
    private BigDecimal longitude;

    @Column(name = "created_at", nullable = false, updatable = false)
    private Instant createdAt = Instant.now();

    protected CustomerAddress() {}

    public CustomerAddress(UUID id, UUID customerId, String label, String street, String number,
                           String neighborhood, String city, String state, String zipCode,
                           String reference, BigDecimal latitude, BigDecimal longitude) {
        this.id = id;
        this.customerId = customerId;
        this.label = (label == null || label.isBlank()) ? "Instalação" : label.trim();
        this.street = street.trim();
        this.number = number.trim();
        this.neighborhood = neighborhood.trim();
        this.city = city.trim();
        this.state = state.trim().toUpperCase();
        this.zipCode = zipCode != null ? zipCode.trim() : null;
        this.reference = reference != null ? reference.trim() : null;
        this.latitude = latitude;
        this.longitude = longitude;
        this.createdAt = Instant.now();
    }

    public UUID getId() { return id; }
    public UUID getCustomerId() { return customerId; }
    public String getLabel() { return label; }
    public String getStreet() { return street; }
    public String getNumber() { return number; }
    public String getNeighborhood() { return neighborhood; }
    public String getCity() { return city; }
    public String getState() { return state; }
    public String getZipCode() { return zipCode; }
    public String getReference() { return reference; }
    public BigDecimal getLatitude() { return latitude; }
    public BigDecimal getLongitude() { return longitude; }
    public Instant getCreatedAt() { return createdAt; }

    public void update(String label, String street, String number, String neighborhood,
                       String city, String state, String zipCode, String reference,
                       BigDecimal latitude, BigDecimal longitude) {
        if (label != null && !label.isBlank()) {
            this.label = label.trim();
        }
        this.street = street.trim();
        this.number = number.trim();
        this.neighborhood = neighborhood.trim();
        this.city = city.trim();
        this.state = state.trim().toUpperCase();
        this.zipCode = zipCode != null ? zipCode.trim() : null;
        this.reference = reference != null ? reference.trim() : null;
        this.latitude = latitude;
        this.longitude = longitude;
    }

    public void updateCoordinates(BigDecimal latitude, BigDecimal longitude, String reference) {
        this.latitude = latitude;
        this.longitude = longitude;
        if (reference != null) {
            this.reference = reference.trim();
        }
    }

    public String formattedSummary() {
        return "%s, %s - %s, %s/%s".formatted(street, number, neighborhood, city, state);
    }
}
