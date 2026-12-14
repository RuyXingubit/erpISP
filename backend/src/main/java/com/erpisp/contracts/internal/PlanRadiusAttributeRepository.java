package com.erpisp.contracts.internal;

import org.springframework.data.jpa.repository.JpaRepository;

import java.util.Collection;
import java.util.List;
import java.util.UUID;

public interface PlanRadiusAttributeRepository extends JpaRepository<PlanRadiusAttribute, UUID> {
    List<PlanRadiusAttribute> findByPlanId(UUID planId);
    List<PlanRadiusAttribute> findByPlanIdIn(Collection<UUID> planIds);
    void deleteByPlanId(UUID planId);
}
