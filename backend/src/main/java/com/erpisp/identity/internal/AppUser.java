package com.erpisp.identity.internal;

import com.erpisp.identity.UserRole;
import com.erpisp.shared.Department;
import jakarta.persistence.*;

import java.time.Instant;
import java.util.*;
import java.util.stream.Collectors;

@Entity
@Table(name = "users", schema = "erp")
public class AppUser {

    @Id
    private UUID id;

    @Column(nullable = false, unique = true, length = 180)
    private String email;

    @Column(name = "password_hash", nullable = false, length = 255)
    private String passwordHash;

    @Column(name = "full_name", nullable = false, length = 160)
    private String fullName;

    @Enumerated(EnumType.STRING)
    @Column(nullable = false, length = 32)
    private UserRole role;

    @Column(nullable = false, length = 160)
    private String departments;

    @Column(nullable = false)
    private boolean active = true;

    @Column(name = "created_at", nullable = false, updatable = false)
    private Instant createdAt = Instant.now();

    protected AppUser() {}

    public AppUser(UUID id, String email, String passwordHash, String fullName, UserRole role,
                   Collection<Department> departments) {
        this.id = id;
        this.email = email.trim().toLowerCase();
        this.passwordHash = passwordHash;
        this.fullName = fullName.trim();
        this.role = role;
        setDepartments(departments);
        this.active = true;
        this.createdAt = Instant.now();
    }

    public static List<Department> defaultDepartmentsForRole(UserRole role) {
        return switch (role) {
            case ADMIN -> List.of(Department.values());
            case FINANCEIRO -> List.of(Department.FINANCEIRO);
            case SUPORTE -> List.of(Department.ATENDIMENTO, Department.TECNICO);
        };
    }

    public UUID getId() { return id; }
    public String getEmail() { return email; }
    public String getPasswordHash() { return passwordHash; }
    public String getFullName() { return fullName; }
    public UserRole getRole() { return role; }
    public boolean isActive() { return active; }
    public Instant getCreatedAt() { return createdAt; }

    public List<Department> getDepartmentList() {
        if (role == UserRole.ADMIN) {
            return List.of(Department.values());
        }
        if (departments == null || departments.isBlank()) {
            return defaultDepartmentsForRole(role);
        }
        EnumSet<Department> set = EnumSet.noneOf(Department.class);
        for (String token : departments.split(",")) {
            String trimmed = token.trim();
            if (!trimmed.isEmpty()) {
                try {
                    set.add(Department.valueOf(trimmed.toUpperCase()));
                } catch (IllegalArgumentException ignored) {
                    // Ignora valores desconhecidos legados
                }
            }
        }
        if (set.isEmpty()) {
            return defaultDepartmentsForRole(role);
        }
        return List.copyOf(set);
    }

    public void setDepartments(Collection<Department> requested) {
        EnumSet<Department> effective = EnumSet.noneOf(Department.class);
        if (this.role == UserRole.ADMIN) {
            effective.addAll(Arrays.asList(Department.values()));
        } else if (requested != null) {
            effective.addAll(requested.stream().filter(Objects::nonNull).toList());
        }
        if (effective.isEmpty()) {
            effective.addAll(defaultDepartmentsForRole(this.role));
        }
        this.departments = effective.stream()
                .map(Department::name)
                .collect(Collectors.joining(","));
    }

    public void setActive(boolean active) { this.active = active; }
    public void setRole(UserRole role) { this.role = role; }
    public void setPasswordHash(String passwordHash) { this.passwordHash = passwordHash; }
}
