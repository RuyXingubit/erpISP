package com.erpisp.contracts.internal;

import jakarta.persistence.*;

import java.util.UUID;

@Entity
@Table(name = "plan_radius_attributes", schema = "erp")
public class PlanRadiusAttribute {

    @Id
    private UUID id;

    @Column(name = "plan_id", nullable = false)
    private UUID planId;

    @Column(nullable = false, length = 120)
    private String attribute;

    @Column(nullable = false, length = 2)
    private String op;

    @Column(nullable = false, length = 255)
    private String value;

    protected PlanRadiusAttribute() {}

    public PlanRadiusAttribute(UUID id, UUID planId, String attribute, String op, String value) {
        this.id = id;
        this.planId = planId;
        this.attribute = attribute.trim();
        this.op = (op == null || op.isBlank()) ? ":=" : op.trim();
        this.value = value.trim();
    }

    public UUID getId() { return id; }
    public UUID getPlanId() { return planId; }
    public String getAttribute() { return attribute; }
    public String getOp() { return op; }
    public String getValue() { return value; }
}
