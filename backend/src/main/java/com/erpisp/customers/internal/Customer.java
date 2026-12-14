package com.erpisp.customers.internal;

import jakarta.persistence.*;

import java.time.Instant;
import java.util.UUID;

@Entity
@Table(name = "customers", schema = "erp")
public class Customer {

    @Id
    private UUID id;

    @Column(name = "person_type", nullable = false, length = 4)
    private String personType;

    @Column(nullable = false, unique = true, length = 20)
    private String document;

    @Column(nullable = false, length = 180)
    private String name;

    @Column(length = 32)
    private String phone;

    @Column(length = 180)
    private String email;

    @Column(nullable = false)
    private boolean active = true;

    @Column(name = "created_at", nullable = false, updatable = false)
    private Instant createdAt = Instant.now();

    protected Customer() {}

    public Customer(UUID id, String personType, String document, String name, String phone, String email) {
        this.id = id;
        this.personType = personType;
        this.document = document;
        this.name = name.trim();
        this.phone = phone != null ? phone.trim() : null;
        this.email = email != null && !email.isBlank() ? email.trim().toLowerCase() : null;
        this.active = true;
        this.createdAt = Instant.now();
    }

    public UUID getId() { return id; }
    public String getPersonType() { return personType; }
    public String getDocument() { return document; }
    public String getName() { return name; }
    public String getPhone() { return phone; }
    public String getEmail() { return email; }
    public boolean isActive() { return active; }
    public Instant getCreatedAt() { return createdAt; }

    public void update(String name, String phone, String email, boolean active) {
        this.name = name.trim();
        this.phone = phone != null ? phone.trim() : null;
        this.email = email != null && !email.isBlank() ? email.trim().toLowerCase() : null;
        this.active = active;
    }
}
